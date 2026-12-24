import DerbyCore
import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

struct AcceptanceCast {
    var level1: [EntryID]
    var level2: [EntryID]
    var level3: [EntryID]
    var open: [EntryID]
    var failedInspection: EntryID
    var unnumbered: EntryID

    var official: [EntryID] { level1 + level2 + level3 }
}

extension AcceptanceEvent {
    func checkIn(
        _ name: String, level: Int64?, class racerClass: RacerClass = .official, number: Int?,
        inspection: Inspection = .passed
    ) throws -> EntryID {
        try engine.saveCheckIn(
            nil,
            CheckInSave(
                details: EntryDetails(
                    racerName: "Racer \(name)", carName: "Car \(name)",
                    levelID: level.map(LevelID.init), class: racerClass, bodyType: .wood),
                carNumber: number, weight: Weight(hundredths: 450), inspection: inspection))
    }

    func registerCars() throws -> AcceptanceCast {
        let unnumbered = try checkIn("Unnumbered", level: 1, number: nil)
        var level1: [EntryID] = []
        for n in 1...6 { level1.append(try checkIn("F\(n)", level: 1, number: n)) }
        level1.append(unnumbered)
        var level2: [EntryID] = []
        for n in 1...5 { level2.append(try checkIn("H\(n)", level: 2, number: 10 + n)) }
        var level3: [EntryID] = []
        for n in 1...2 { level3.append(try checkIn("M\(n)", level: 3, number: 20 + n)) }
        var open: [EntryID] = []
        for n in 1...4 {
            open.append(try checkIn("O\(n)", level: nil, class: .open, number: 30 + n))
        }
        let failed = try checkIn("Failed", level: 2, number: 16, inspection: .failed)
        return AcceptanceCast(
            level1: level1, level2: level2, level3: level3, open: open, failedInspection: failed,
            unnumbered: unnumbered)
    }

    func runWholeEvent() async throws {
        let cast = try registerCars()
        try verify("registered")

        let preview = try engine.previewSchedule()
        #expect(preview.excluded.map(\.entryID) == [cast.failedInspection])
        let numbers = try engine.assignNumbers()
        #expect(Set(numbers.keys) == [cast.unnumbered])
        #expect(engine.snapshot.roster.allSatisfy { $0.carNumber != nil })

        let build = try engine.buildSchedule(seed: config.scheduleSeed)
        try verifySeedReproducesSchedule(build.seed)
        try verify("scheduled")
        if config.grouping == .separate {
            try engine.moveLevel(LevelID(2), direction: .up)
            #expect(try nextRaceable().groupKey == "level-2")
        }

        try await raceOpeningHeats()
        let jumped = try await raceJumpedRail()
        try await raceVoidsAndRerun(except: jumped)
        let withdrawn = try await withdrawAndRemove(avoiding: jumped, cast: cast)
        try await raceThroughForceQuit()
        try await reinstate(withdrawn)
        try await raceExhibitionThenRestoreBackup(cast)

        try await raceRemaining()
        try verify("all heats raced")
        try await settleTies(cast)
        try judgeDesignAwards()
        try verify("judged")

        try verifyFinished("finished")
        try verifyExport("finished")
        try await reopenAndConfirmUnchanged(seed: build.seed)
    }

    // MARK: Steps

    private func raceOpeningHeats() async throws {
        let first = try await raceNextHeat()
        try verify("heat 1")
        let second = try nextRaceable().id
        try await engine.stageHeat(second)
        try engine.unstage(heat: second)
        #expect(try status(second) == .queued)
        if config.mode == .simulator {
            try await engine.stageHeat(second)
            try await engine.arm(heat: second)
            try engine.disarm(heat: second)
            #expect(try status(second) == .staged)
        }
        try await race(second)
        try verify("heat 2")
        #expect(try status(first) == .done)
    }

    private func raceJumpedRail() async throws -> EntryID {
        let third = try nextRaceable()
        let car = try #require(present(third).last)
        try await race(third.id, outcomes: [car.lane: .jumpedRail])
        let run = try #require(try acceptedRuns(third.id).first { $0.lane == car.lane })
        #expect(run.outcome == .jumpedRail && run.timeUs == nil)
        try verify("jumped rail")

        let rerun = try engine.rerunCar(car.entry, in: third.id)
        let queued = try heat(rerun)
        #expect(queued.status == .queued && queued.lanes.compactMap { $0 } == [car.entry])
        #expect(queued.lanes[car.lane - 1] == car.entry)
        try verify("re-run of the jumped car")
        return car.entry
    }

    private func raceVoidsAndRerun(except jumped: EntryID) async throws {
        let fourth = try await raceNextHeat()
        try engine.voidHeat(fourth)
        #expect(try status(fourth) == .voided)
        try verify("voided heat")
        try engine.restoreHeat(fourth)
        #expect(try status(fourth) == .done)
        try verify("restored heat")

        let fifth = try await raceNextHeat()
        let fifthCars = try carsOf(fifth)
        try engine.voidHeat(fifth)
        for car in fifthCars {
            let made = try engine.scheduleMakeUps(for: car)
            #expect(!made.isEmpty, "a voided heat leaves \(car.rawValue) short of a lane")
            for id in made {
                let heat = try heat(id)
                #expect(heat.kind == .oneOff && heat.counts && heat.status == .queued)
            }
        }
        try verify("make-up heats")

        let sixth = try await raceNextHeat()
        guard case .newHeat(let again) = try engine.rerunHeat(sixth) else {
            Issue.record("a Done heat re-runs as a new heat")
            return
        }
        let copy = try heat(again)
        #expect(copy.lanes == (try heat(sixth)).lanes && copy.status == .queued)
        try verify("re-run heat")
    }

    private func withdrawAndRemove(
        avoiding jumped: EntryID, cast: AcceptanceCast
    ) async throws -> EntryID {
        let queued = heats.filter { $0.status == .queued && $0.kind == .scheduled }
        let candidates = queued.flatMap { $0.lanes.compactMap { $0 } }.filter {
            cast.official.contains($0) && $0 != jumped
        }
        var seen = Set<EntryID>()
        let pool = (candidates.filter { cast.level1.contains($0) } + candidates).filter {
            seen.insert($0).inserted
        }
        let withdrawn = try #require(pool.first)
        let removed = try #require(pool.first { $0 != withdrawn })
        try engine.withdraw(withdrawn)
        try engine.remove(removed, reason: "Moved away")
        try verify("withdrawn and removed")

        let next = try nextRaceable()
        let before = next.lanes
        if before.count >= 2, before[0] != nil, before[1] != nil {
            if case .needsConfirmation(let proposal) = try engine.swapLanes(heat: next.id, 1, 2) {
                try engine.confirm(proposal)
            }
            let after = try heat(next.id).lanes
            #expect(after[0] == before[1] && after[1] == before[0], "lanes 1 and 2 swapped")
        }
        for _ in 0..<2 { try await raceNextHeat() }
        try verify("raced without the withdrawn and removed cars")
        return withdrawn
    }

    private func raceThroughForceQuit() async throws {
        let crashed = try nextRaceable().id
        try await leaveResultPending(crashed)
        let saved = try pendingRuns(crashed).count
        #expect(saved == present(try heat(crashed)).count && saved > 0)
        try await reopen()
        #expect(try status(crashed) == .staged, "an interrupted heat is Staged again")
        #expect(try pendingRuns(crashed).count == saved, "the pending result survives the quit")
        try engine.acceptPending(heat: crashed)
        try verify("pending result accepted after a force quit")

        let armed = try nextRaceable().id
        try await engine.stageHeat(armed)
        if config.mode == .simulator { try await engine.arm(heat: armed) }
        try await reopen()
        #expect(try status(armed) == .staged)
        try await race(armed)
        try verify("armed heat recovered after a force quit")
        #expect(engine.snapshot.racingStarted)
    }

    private func reinstate(_ car: EntryID) async throws {
        let outcome = try engine.reinstate(car, scheduleMakeUps: true)
        #expect(outcome.refilledLanes.count + outcome.makeUpHeats.count > 0)
        for id in outcome.makeUpHeats {
            let made = try heat(id)
            #expect(made.kind == .oneOff && made.counts)
        }
        try verify("reinstated")
    }

    private func raceExhibitionThenRestoreBackup(_ cast: AcceptanceCast) async throws {
        let lanes =
            [cast.level2[0], cast.level2[1]].map { Optional($0) }
            + [EntryID?](repeating: nil, count: config.laneCount - 2)
        let exhibition = try engine.addOneOffHeat(lanes: lanes, counts: false)
        try await race(exhibition)
        #expect(try !heat(exhibition).counts)
        try verify("exhibition heat")

        try await raceNextHeat()
        await engine.waitForBackups()
        let before = engine.snapshot
        let runs = try loadRaw().runRecords
        let audit = try auditCount()
        try await restoreNewestBackup()
        #expect(engine.snapshot == before, "the restored event is the event that was backed up")
        #expect(try loadRaw().runRecords == runs)
        #expect(try auditCount() == audit, "the audit history is in the backup")
        try verify("restored from backup")
    }

    private func settleTies(_ cast: AcceptanceCast) async throws {
        let tied = Array(cast.open.prefix(3))
        let raw = try loadRaw()
        let lanes = Set(
            raw.runRecords.filter { tied.contains(EntryID($0.entryID)) && $0.acceptedAt != nil }
                .map { LaneKey(heat: Int($0.heatID), lane: $0.lane) })
        for key in lanes.sorted() {
            try engine.editRun(heat: key.heat, lane: key.lane, time: "3", outcome: .finished)
        }
        let open = try #require(
            engine.snapshot.runOffs.ties.first { $0.group == .open },
            "equal times leave the Open class tied for an award place")
        #expect(Set(open.entries).isSubset(of: Set(cast.open)) && open.entries.count >= 3)
        try verify("tied")

        var rounds = 0
        while let tie = engine.snapshot.runOffs.ties.first {
            rounds += 1
            #expect(rounds <= 8, "run-offs keep tying")
            guard rounds <= 8 else { return }
            let build = try engine.buildRunOff(for: tie, lanes: .randomDraw(seed: UInt64(rounds) * 101))
            #expect(!build.heatIDs.isEmpty)
            #expect(engine.snapshot.runOffs.ties.first { $0.entries == tie.entries }?.openRound != nil)
            for id in build.heatIDs { try await race(id, equal: rounds == 1) }
            try verify("run-off round \(rounds)")
        }
        #expect(rounds >= 2, "the first run-off was raced to a dead heat and had to be run again")
        let statuses = engine.snapshot.runOffs.rounds.map(\.status)
        #expect(statuses.contains(.tiedAgain) && statuses.contains(.settled))

        let raw2 = try loadRaw()
        let standings = Ranking.standings(
            group: .open, entries: raw2.entries, runs: raw2.runs, heats: raw2.heats,
            runOffs: raw2.rounds, settings: raw2.settings)
        let places = standings.rows.filter { tied.contains($0.entry) }.map(\.place)
        #expect(Set(places).count == tied.count, "the run-offs gave each tied car its own place")
        #expect(standings.rows.filter { tied.contains($0.entry) }.allSatisfy { $0.settledByRunOff })
        #expect(standings.awardTies.isEmpty)
    }

    private func judgeDesignAwards() throws {
        let judges = try (1...3).map { try engine.addJudge("Judge \($0)") }
        let award = try #require(
            engine.snapshot.judging.report.awards.first { !$0.eligible.isEmpty })
        let winner = award.eligible[0]
        for judge in judges {
            try engine.castVote(judge: judge, key: award.key, entry: winner)
        }
        let decided = engine.snapshot.judging.report.awards.first { $0.key == award.key }
        guard case .decided(let chosen, _) = decided?.status else {
            Issue.record("three matching votes decide \(award.key)")
            return
        }
        #expect(chosen == winner)
    }

    private func reopenAndConfirmUnchanged(seed: UInt64) async throws {
        let before = engine.snapshot
        try await reopen()
        #expect(engine.snapshot == before, "reopening a finished event shows the same event")
        #expect(engine.snapshot.schedule.seed == seed)
        try verify("reopened")
        try verifyFinished("reopened")
    }

    private func verifySeedReproducesSchedule(_ seed: UInt64) throws {
        let snapshot = engine.snapshot
        #expect(snapshot.schedule.seed == seed)
        let plan = try HeatPlan.build(
            entries: snapshot.roster, levels: snapshot.levels, settings: snapshot.settings,
            seed: seed)
        let stored = snapshot.schedule.heats.filter { $0.stage == .main && $0.kind == .scheduled }
            .sorted { $0.sequence < $1.sequence }
        #expect(stored.map(\.lanes) == plan.heats.map(\.lanes))
        #expect(stored.map(\.groupKey) == plan.heats.map(\.groupKey))
    }

    private func auditCount() throws -> Int {
        try store.database.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM audit_entry")! }
    }
}

struct LaneKey: Hashable, Comparable {
    var heat: Int
    var lane: Int

    static func < (a: LaneKey, b: LaneKey) -> Bool { (a.heat, a.lane) < (b.heat, b.lane) }
}
