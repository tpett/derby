import Foundation
import Testing

@testable import DerbyCore

private let foxes = LevelID(1)
private let levels = [Level(id: foxes, name: "Foxes", sortOrder: 0)]

private func entry(
    _ id: Int64, class cls: RacerClass = .official, withdrawn: Bool = false
) -> Entry {
    Entry(
        id: EntryID(id), racerName: "Racer \(id)", carName: "Car \(id)", carNumber: Int(id),
        levelID: cls == .open ? nil : foxes, class: cls, bodyType: .wood, checkedIn: true,
        withdrawnAt: withdrawn ? Date(timeIntervalSince1970: 1) : nil)
}

private func settings(awards: Int = 3, finalists: Int = 1, champion: Bool = false) -> Settings {
    var s = Settings()
    s.laneCount = 4
    s.dropSlowest = false
    s.awardsPerLevel = awards
    s.finalistsPerLevel = finalists
    s.championEnabled = champion
    return s
}

private struct Event {
    var entries: [Entry] = []
    var runs: [Run] = []
    var heats: [Heat] = []
    var rounds: [RunOffRound] = []

    mutating func race(_ e: Entry, _ us: Int) {
        entries.append(e)
        let id = Int(e.id.rawValue)
        for lane in 1...4 {
            let heat = id * 10 + lane
            heats.append(Heat(id: heat, sequence: heat, status: .done))
            runs.append(
                Run(
                    heatID: heat, attempt: 1, lane: lane, entryID: e.id, timeUs: us,
                    outcome: .finished, acceptedAt: 1))
        }
    }

    mutating func runOff(
        heat: Int, status: HeatStatus = .done, times: [Int64: Int?] = [:], at accepted: Int64 = 100
    ) {
        heats.append(Heat(id: heat, stage: .runoff, kind: .oneOff, sequence: heat, counts: false, status: status))
        for (lane, car) in times.keys.sorted().enumerated() {
            let time = times[car]!
            runs.append(
                Run(
                    heatID: heat, attempt: 1, lane: lane + 1, entryID: EntryID(car), timeUs: time,
                    outcome: time == nil ? .dnf : .finished, acceptedAt: accepted))
        }
    }

    func report(_ s: Settings = settings()) -> RunOffReport {
        RunOffReport.make(
            levels: levels, entries: entries, runs: runs, heats: heats, rounds: rounds, settings: s)
    }
}

private func tied(_ n: Int, others: [Int] = []) -> Event {
    var event = Event()
    for id in 1...n { event.race(entry(Int64(id)), 3_000_000) }
    for (offset, us) in others.enumerated() { event.race(entry(Int64(100 + offset)), us) }
    return event
}

private func round(_ cars: [Int64], heats: [Int]) -> RunOffRound {
    RunOffRound(tied: Set(cars.map(EntryID.init)), heatIDs: Set(heats))
}

private func ids(_ cars: Int64...) -> [EntryID] { cars.map(EntryID.init) }

struct RunOffReportTests {
    @Test(arguments: 2...4)
    func aTieForAnAwardPlaceIsListedWithItsCars(count: Int) {
        let event = tied(count, others: [4_000_000])
        let ties = event.report().ties
        #expect(ties.count == 1)
        #expect(ties[0].group == .level(foxes))
        #expect(ties[0].place == 1)
        #expect(ties[0].entries == (1...count).map { EntryID(Int64($0)) })
        #expect(ties[0].reasons == [.award])
        #expect(ties[0].openRound == nil && ties[0].racedRounds == 0)
    }

    @Test func aTieBelowTheAwardPlacesIsNotListed() {
        var event = Event()
        event.race(entry(1), 3_000_000)
        event.race(entry(2), 3_500_000)
        event.race(entry(3), 3_500_000)
        #expect(event.report(settings(awards: 1)).ties.isEmpty)
    }

    @Test func aTieAcrossTheFinalistCutIsListedWhenTheChampionRaceIsOn() {
        var event = Event()
        event.race(entry(1), 3_000_000)
        event.race(entry(2), 3_500_000)
        event.race(entry(3), 3_500_000)
        let on = event.report(settings(awards: 1, finalists: 2, champion: true)).ties
        #expect(on.map(\.entries) == [ids(2, 3)])
        #expect(on.map(\.reasons) == [[.finalistCut]])
        #expect(event.report(settings(awards: 1, finalists: 2, champion: false)).ties.isEmpty)
    }

    @Test func aTieInsideTheFinalistCutNeedsNoRunOff() {
        var event = Event()
        event.race(entry(1), 3_500_000)
        event.race(entry(2), 3_500_000)
        let ties = event.report(settings(awards: 1, finalists: 3, champion: true)).ties
        #expect(ties.map(\.reasons) == [[.award]])
        var below = Event()
        below.race(entry(1), 3_000_000)
        below.race(entry(2), 3_500_000)
        below.race(entry(3), 3_500_000)
        #expect(below.report(settings(awards: 1, finalists: 3, champion: true)).ties.isEmpty)
    }

    @Test func aTieThatIsBothAnAwardAndAFinalistCutTieSaysSo() {
        let ties = tied(2).report(settings(awards: 3, finalists: 1, champion: true)).ties
        #expect(ties.map(\.reasons) == [[.award, .finalistCut]])
    }

    @Test func anOpenClassTieIsListedButHasNoFinalistCut() {
        var event = Event()
        event.race(entry(1, class: .open), 3_000_000)
        event.race(entry(2, class: .open), 3_000_000)
        let ties = event.report(settings(awards: 1, finalists: 1, champion: true)).ties
        #expect(ties.map(\.group) == [.open])
        #expect(ties.map(\.reasons) == [[.award]])
    }

    @Test func aBuiltRunOffIsTheTiesOpenRoundUntilItIsRaced() {
        var event = tied(3)
        event.heats.append(Heat(id: 900, stage: .runoff, kind: .oneOff, sequence: 900, counts: false, status: .queued))
        event.rounds = [round([1, 2, 3], heats: [900])]
        let report = event.report()
        #expect(report.ties.map(\.openRound) == [event.rounds[0]])
        #expect(report.rounds.map(\.status) == [.awaitingResults])
    }

    @Test func aRunOffAcrossSeveralHeatsAwaitsUntilEveryHeatIsAccepted() {
        var event = tied(5)
        event.runOff(heat: 900, times: [1: 3_100_000, 2: 3_200_000, 3: 3_300_000])
        event.heats.append(Heat(id: 901, stage: .runoff, kind: .oneOff, sequence: 901, counts: false, status: .queued))
        event.rounds = [round([1, 2, 3, 4, 5], heats: [900, 901])]
        #expect(event.report().rounds.map(\.status) == [.awaitingResults])
        event.heats.removeAll { $0.id == 901 }
        event.runOff(heat: 901, times: [4: 3_050_000, 5: 3_400_000])
        let report = event.report()
        #expect(report.rounds.map(\.status) == [.settled])
        #expect(report.ties.isEmpty)
    }

    @Test func aRunOffThatSettlesTheTieLeavesNothingToList() {
        var event = tied(2)
        event.runOff(heat: 900, times: [1: 3_100_000, 2: 3_200_000])
        event.rounds = [round([1, 2], heats: [900])]
        let report = event.report()
        #expect(report.ties.isEmpty)
        #expect(report.rounds.map(\.status) == [.settled])
    }

    @Test func aRunOffThatTiesIsFlaggedAndTheTieIsListedAgain() {
        var event = tied(2)
        event.runOff(heat: 900, times: [1: 3_100_000, 2: 3_100_000], at: 100)
        event.rounds = [round([1, 2], heats: [900])]
        let first = event.report()
        #expect(first.rounds.map(\.status) == [.tiedAgain])
        #expect(first.ties.map(\.openRound) == [nil])
        #expect(first.ties.map(\.racedRounds) == [1])

        event.heats.append(Heat(id: 901, stage: .runoff, kind: .oneOff, sequence: 901, counts: false, status: .queued))
        event.rounds.append(round([1, 2], heats: [901]))
        let second = event.report()
        #expect(second.ties.map(\.openRound) == [event.rounds[1]])
        #expect(second.ties.map(\.racedRounds) == [1])
    }

    @Test func aRunOffForADifferentSetOfCarsIsStale() {
        var event = tied(3)
        event.runOff(heat: 900, times: [1: 3_100_000, 2: 3_200_000])
        event.rounds = [round([1, 2], heats: [900])]
        let report = event.report()
        #expect(report.rounds.map(\.status) == [.stale])
        #expect(report.ties.map(\.entries) == [ids(1, 2, 3)])
        #expect(report.ties.map(\.openRound) == [nil])
    }

    @Test func aCorrectionThatBreaksTheTieMakesTheRunOffStale() {
        var event = tied(2)
        event.runOff(heat: 900, times: [1: 3_100_000, 2: 3_200_000])
        event.rounds = [round([1, 2], heats: [900])]
        #expect(event.report().rounds.map(\.status) == [.settled])
        for index in event.runs.indices where event.runs[index].entryID == EntryID(2) {
            if event.runs[index].heatID < 900 { event.runs[index].timeUs = 3_400_000 }
        }
        let report = event.report()
        #expect(report.rounds.map(\.status) == [.stale])
        #expect(report.ties.isEmpty)
    }

    @Test func aWithdrawnTiedCarMakesTheRunOffStale() {
        var event = tied(3)
        event.runOff(heat: 900, times: [1: 3_100_000, 2: 3_200_000, 3: 3_300_000])
        event.rounds = [round([1, 2, 3], heats: [900])]
        event.entries[2] = entry(3, withdrawn: true)
        let report = event.report()
        #expect(report.rounds.map(\.status) == [.stale])
        #expect(report.ties.map(\.entries) == [ids(1, 2)])
    }

    @Test func aRunOffWhoseHeatsAreAllVoidedIsAbandonedAndTheTieNeedsANewOne() {
        var event = tied(2)
        event.runOff(heat: 900, status: .voided, times: [1: 3_100_000, 2: 3_200_000])
        event.rounds = [round([1, 2], heats: [900])]
        let report = event.report()
        #expect(report.rounds.map(\.status) == [.abandoned])
        #expect(report.ties.map(\.openRound) == [nil])
    }

    @Test func aRunOffForAnUnfinishedTieIsStale() {
        var event = Event()
        event.race(entry(1), 3_000_000)
        event.entries.append(entry(2))
        event.heats.append(Heat(id: 900, stage: .runoff, kind: .oneOff, sequence: 900, counts: false, status: .queued))
        event.rounds = [round([1, 2], heats: [900])]
        #expect(event.report().rounds.map(\.status) == [.stale])
    }
}
