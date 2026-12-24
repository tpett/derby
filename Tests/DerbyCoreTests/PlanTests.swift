import Foundation
import Testing

@testable import DerbyCore

private let levels = [
    Level(id: LevelID(1), name: "Foxes", sortOrder: 0),
    Level(id: LevelID(2), name: "Hawks", sortOrder: 1),
    Level(id: LevelID(3), name: "Lions", sortOrder: 2),
]

private func car(
    _ id: Int64, level: Int64?, class cls: RacerClass = .official, checkedIn: Bool = true,
    weight: Int? = 400, inspection: Inspection = .passed, override: Bool = false,
    withdrawn: Bool = false
) -> Entry {
    Entry(
        id: EntryID(id), racerName: "Racer \(id)", carName: "Car \(id)", carNumber: Int(id),
        levelID: level.map(LevelID.init), class: cls, bodyType: .wood, checkedIn: checkedIn,
        weight: weight.map(Weight.init(hundredths:)), inspection: inspection,
        overrideReady: override, withdrawnAt: withdrawn ? Date(timeIntervalSince1970: 1) : nil)
}

private func settings(
    _ grouping: Grouping, lanes: Int = 4, open: Bool = true
) -> Settings {
    var s = Settings()
    s.grouping = grouping
    s.laneCount = lanes
    s.openClassEnabled = open
    return s
}

private let roster: [Entry] = [
    car(1, level: 1), car(2, level: 1), car(3, level: 2), car(4, level: 3), car(5, level: 3),
    car(6, level: nil, class: .open), car(7, level: nil, class: .open),
]

@Suite struct HeatPlanGroupingTests {
    @Test func separateGivesOneGroupPerLevelInOrderThenOpen() throws {
        let plan = try HeatPlan.build(
            entries: roster, levels: levels, settings: settings(.separate), seed: 1)
        #expect(plan.groups.map(\.key) == ["level-1", "level-2", "level-3", "open"])
        #expect(
            plan.groups.map(\.entries) == [
                [EntryID(1), EntryID(2)], [EntryID(3)], [EntryID(4), EntryID(5)],
                [EntryID(6), EntryID(7)],
            ])
    }

    @Test func separateFollowsOperatorLevelOrder() throws {
        var reordered = levels
        reordered[0].sortOrder = 2
        reordered[2].sortOrder = 0
        let plan = try HeatPlan.build(
            entries: roster, levels: reordered, settings: settings(.separate), seed: 1)
        #expect(plan.groups.map(\.key) == ["level-3", "level-2", "level-1", "open"])
    }

    @Test func mixedGivesOneOfficialGroupThenOpen() throws {
        let plan = try HeatPlan.build(
            entries: roster, levels: levels, settings: settings(.mixed), seed: 1)
        #expect(plan.groups.map(\.key) == ["official", "open"])
        #expect(plan.groups[0].entries == (1...5).map { EntryID($0) })
    }

    @Test(arguments: [Grouping.separate, .mixed])
    func openIsLastEvenWhenListedFirst(grouping: Grouping) throws {
        let plan = try HeatPlan.build(
            entries: roster.reversed(), levels: levels, settings: settings(grouping), seed: 1)
        #expect(plan.groups.last?.key == "open")
        #expect(plan.groups.dropLast().allSatisfy { $0.key != "open" })
        #expect(plan.heats.last?.groupKey == "open")
    }

    @Test func openCarWithALevelStaysInOpen() throws {
        let entries = [car(1, level: 1), car(2, level: 1, class: .open)]
        let plan = try HeatPlan.build(
            entries: entries, levels: levels, settings: settings(.separate), seed: 1)
        #expect(plan.groups.map(\.key) == ["level-1", "open"])
        #expect(plan.groups[1].entries == [EntryID(2)])
    }

    @Test func emptyGroupsAreOmitted() throws {
        let plan = try HeatPlan.build(
            entries: [car(1, level: 2)], levels: levels, settings: settings(.separate), seed: 1)
        #expect(plan.groups.map(\.key) == ["level-2"])
    }

    @Test func noEntriesGivesEmptyPlan() throws {
        let plan = try HeatPlan.build(entries: [], levels: levels, settings: settings(.mixed), seed: 1)
        #expect(plan.groups.isEmpty && plan.heats.isEmpty && plan.excluded.isEmpty)
    }

    @Test func openClassDisabledExcludesOpenCars() throws {
        let plan = try HeatPlan.build(
            entries: roster, levels: levels, settings: settings(.mixed, open: false), seed: 1)
        #expect(plan.groups.map(\.key) == ["official"])
        #expect(plan.excluded.map(\.entryID) == [EntryID(6), EntryID(7)])
        #expect(plan.excluded.allSatisfy { $0.reason == .openClassDisabled })
    }

    @Test func officialCarWithUnknownOrDisabledLevelIsExcluded() throws {
        var lv = levels
        lv[1].enabled = false
        let entries = [car(1, level: 1), car(2, level: 2), car(3, level: 99), car(4, level: nil)]
        let plan = try HeatPlan.build(
            entries: entries, levels: lv, settings: settings(.separate), seed: 1)
        #expect(plan.groups.map(\.key) == ["level-1"])
        #expect(plan.excluded.map(\.entryID) == [EntryID(2), EntryID(3), EntryID(4)])
        #expect(plan.excluded.allSatisfy { $0.reason == .noRacingLevel })
    }
}

@Suite struct HeatPlanExclusionTests {
    @Test func listsEveryNotReadyCarWithItsChip() throws {
        let entries = [
            car(1, level: 1),
            car(2, level: 1, checkedIn: false),
            car(3, level: 1, weight: nil),
            car(4, level: 1, weight: 501),
            car(5, level: 1, inspection: .none),
            car(6, level: 1, inspection: .failed),
        ]
        let plan = try HeatPlan.build(
            entries: entries, levels: levels, settings: settings(.mixed), seed: 1)
        #expect(plan.groups[0].entries == [EntryID(1)])
        #expect(plan.excluded.map(\.entryID) == (2...6).map { EntryID($0) })
        #expect(
            plan.excluded.map(\.reason) == [
                .status(.notHere), .status(.needsWeighIn), .status(.overLimit),
                .status(.needsInspection), .status(.failedInspection),
            ])
    }

    @Test func openCarOnlyNeedsToBePresent() throws {
        let entries = [
            car(1, level: nil, class: .open, weight: nil, inspection: .none),
            car(2, level: nil, class: .open, checkedIn: false),
        ]
        let plan = try HeatPlan.build(
            entries: entries, levels: levels, settings: settings(.mixed), seed: 1)
        #expect(plan.groups.map(\.entries) == [[EntryID(1)]])
        #expect(plan.excluded.map(\.entryID) == [EntryID(2)])
    }

    @Test func overriddenCarIsScheduledAndReported() throws {
        let entries = [car(1, level: 1), car(2, level: 1, checkedIn: false, override: true)]
        let plan = try HeatPlan.build(
            entries: entries, levels: levels, settings: settings(.mixed), seed: 1)
        #expect(plan.groups[0].entries == [EntryID(1), EntryID(2)])
        #expect(plan.overridden == [EntryID(2)])
        #expect(plan.excluded.isEmpty)
    }

    @Test func withdrawnAndRemovedCarsAreListedWithChipButNotScheduled() throws {
        var removed = car(2, level: 1)
        removed.removedAt = Date(timeIntervalSince1970: 3)
        var both = car(4, level: 1, override: true)
        both.removedAt = Date(timeIntervalSince1970: 3)
        both.withdrawnAt = Date(timeIntervalSince1970: 1)
        let entries = [car(1, level: 1), removed, car(3, level: 1, withdrawn: true), both]
        let plan = try HeatPlan.build(
            entries: entries, levels: levels, settings: settings(.mixed), seed: 1)
        #expect(plan.groups[0].entries == [EntryID(1)])
        #expect(plan.excluded.map(\.entryID) == [EntryID(2), EntryID(3), EntryID(4)])
        #expect(
            plan.excluded.map(\.reason) == [
                .status(.removed), .status(.withdrawn), .status(.removed),
            ])
        #expect(plan.overridden.isEmpty)
    }
}

@Suite struct HeatPlanHeatsTests {
    @Test(arguments: [Grouping.separate, .mixed])
    func sequencesAreContiguousFromOneAndHeatsAreScheduledMainCounting(grouping: Grouping) throws {
        let plan = try HeatPlan.build(
            entries: roster, levels: levels, settings: settings(grouping), seed: 5)
        #expect(plan.heats.map(\.sequence) == Array(1...plan.heats.count))
        #expect(plan.heats.allSatisfy { $0.stage == .main && $0.kind == .scheduled && $0.counts })
        #expect(plan.heats.allSatisfy { $0.lanes.count == 4 })
    }

    @Test func heatCountIsSumOfGroupRotations() throws {
        let plan = try HeatPlan.build(
            entries: roster, levels: levels, settings: settings(.separate), seed: 5)
        #expect(plan.groups.map(\.schedule.heats.count) == [4, 4, 4, 4])
        #expect(plan.heats.count == 16)
        #expect(
            plan.heats.map(\.groupKey)
                == plan.groups.flatMap {
                    Array(repeating: $0.key, count: $0.schedule.heats.count)
                })
    }

    @Test(arguments: [Grouping.separate, .mixed], [2, 3, 4])
    func everyCarRunsEachLaneExactlyOnce(grouping: Grouping, lanes: Int) throws {
        let plan = try HeatPlan.build(
            entries: roster, levels: levels, settings: settings(grouping, lanes: lanes), seed: 9)
        for group in plan.groups {
            for id in group.entries {
                let laneNumbers = plan.heats.filter { $0.groupKey == group.key }
                    .compactMap { $0.lanes.firstIndex(of: id) }
                #expect(laneNumbers.sorted() == Array(0..<lanes))
            }
        }
        #expect(plan.heats.allSatisfy { $0.lanes.count == lanes })
    }

    @Test func sameSeedReproducesAndSeedIsStored() throws {
        let a = try HeatPlan.build(entries: roster, levels: levels, settings: settings(.mixed), seed: 3)
        let b = try HeatPlan.build(
            entries: roster.reversed(), levels: levels, settings: settings(.mixed), seed: 3)
        #expect(a == b)
        #expect(a.seed == 3)
    }
}

@Suite struct HeatPlanLockTests {
    struct Case: Sendable, CustomTestStringConvertible {
        var status: HeatStatus
        var kind: HeatKind
        var stage: HeatStage
        var counts: Bool
        var accepted: Bool
        var testDescription: String { "\(status) \(kind) \(stage) counts=\(counts) accepted=\(accepted)" }
    }

    static let cases: [Case] = {
        let kinds: [HeatKind] = [.scheduled, .oneOff]
        let stages: [HeatStage] = [.main, .runoff, .champion, .championRunoff]
        return HeatStatus.allCases.flatMap { status in
            kinds.flatMap { kind in
                stages.flatMap { stage in
                    [true, false].flatMap { counts in
                        [true, false].map { accepted in
                            Case(
                                status: status, kind: kind, stage: stage, counts: counts,
                                accepted: accepted)
                        }
                    }
                }
            }
        }
    }()

    @Test func emptyHeatListCanRebuild() {
        #expect(HeatPlan.canRebuild(heats: []))
    }

    @Test(arguments: cases)
    func lockFollowsAcceptedRunsOnly(c: Case) {
        let heats = [
            Heat(id: 1, sequence: 1),
            Heat(
                id: 2, stage: c.stage, kind: c.kind, sequence: 2, counts: c.counts,
                status: c.status, hasAcceptedRuns: c.accepted),
            Heat(id: 3, sequence: 3, status: .voided),
        ]
        #expect(HeatPlan.canRebuild(heats: heats) == !c.accepted)
    }
}

@Suite struct HeatPlanValidationTests {
    @Test(arguments: [(1, false), (2, true), (3, true), (4, true), (5, false), (0, false), (-1, false)])
    func buildAcceptsOnlyTwoToFourLanes(lanes: Int, valid: Bool) throws {
        let build = {
            try HeatPlan.build(
                entries: roster, levels: levels, settings: settings(.mixed, lanes: lanes), seed: 1)
        }
        if valid {
            #expect(try build().heats.allSatisfy { $0.lanes.count == lanes })
        } else {
            #expect(throws: PlanError.unsupportedLaneCount(lanes)) { try build() }
        }
    }

    @Test(arguments: [1, 5])
    func badLaneCountIsRejectedEvenWithNoCars(lanes: Int) {
        #expect(throws: PlanError.unsupportedLaneCount(lanes)) {
            try HeatPlan.build(
                entries: [], levels: levels, settings: settings(.mixed, lanes: lanes), seed: 1)
        }
    }

    @Test(arguments: [(1, false), (2, true), (4, true), (5, false), (0, false)])
    func makeUpHeatsAcceptOnlyTwoToFourLanes(lanes: Int, valid: Bool) throws {
        let make = {
            try HeatPlan.makeUpHeats(
                for: EntryID(8), groupKey: "open", laneCount: lanes, countedLanes: [],
                firstSequence: 1)
        }
        if valid {
            #expect(try make().count == lanes)
        } else {
            #expect(throws: PlanError.unsupportedLaneCount(lanes)) { try make() }
        }
    }

    @Test func duplicateEntryIDsAreRejected() {
        let entries = [car(1, level: 1), car(2, level: 1), car(1, level: 2)]
        #expect(throws: PlanError.duplicateEntryID(EntryID(1))) {
            try HeatPlan.build(
                entries: entries, levels: levels, settings: settings(.separate), seed: 1)
        }
    }

    @Test func duplicateIDsAreRejectedEvenWhenNotScheduled() {
        let entries = [car(1, level: 1), car(1, level: 1, checkedIn: false)]
        #expect(throws: PlanError.duplicateEntryID(EntryID(1))) {
            try HeatPlan.build(
                entries: entries, levels: levels, settings: settings(.mixed), seed: 1)
        }
    }
}

@Suite struct HeatPlanMakeUpTests {
    @Test func lateArrivalGetsOneCountingOneOffHeatPerMissingLane() throws {
        let heats = try HeatPlan.makeUpHeats(
            for: EntryID(8), groupKey: "official", laneCount: 4, countedLanes: [],
            firstSequence: 12)
        #expect(heats.map(\.sequence) == [12, 13, 14, 15])
        #expect(
            heats.map(\.lanes) == [
                [EntryID(8), nil, nil, nil], [nil, EntryID(8), nil, nil],
                [nil, nil, EntryID(8), nil], [nil, nil, nil, EntryID(8)],
            ])
        #expect(
            heats.allSatisfy {
                $0.kind == .oneOff && $0.counts && $0.stage == .main && $0.groupKey == "official"
            })
    }

    @Test func onlyLanesStillNeededAreFilled() throws {
        let heats = try HeatPlan.makeUpHeats(
            for: EntryID(8), groupKey: "level-2", laneCount: 4, countedLanes: [1, 3],
            firstSequence: 5)
        #expect(
            heats.map(\.lanes) == [
                [nil, EntryID(8), nil, nil], [nil, nil, nil, EntryID(8)],
            ])
        #expect(heats.map(\.sequence) == [5, 6])
    }

    @Test func nothingNeededGivesNoHeats() throws {
        #expect(
            try HeatPlan.makeUpHeats(
                for: EntryID(8), groupKey: "open", laneCount: 3, countedLanes: [1, 2, 3],
                firstSequence: 1
            ).isEmpty)
    }

    @Test func lanesOutsideTheTrackAreIgnored() throws {
        let heats = try HeatPlan.makeUpHeats(
            for: EntryID(8), groupKey: "open", laneCount: 2, countedLanes: [0, 1, 7],
            firstSequence: 1)
        #expect(heats.map(\.lanes) == [[nil, EntryID(8)]])
    }
}

@Suite struct HeatPlanSummaryTests {
    private func cars(_ counts: [Int]) -> [Entry] {
        var next: Int64 = 0
        var entries: [Entry] = []
        for (level, count) in counts.enumerated() {
            for _ in 0..<count {
                next += 1
                entries.append(
                    car(next, level: level == 3 ? nil : Int64(level + 1), class: level == 3 ? .open : .official))
            }
        }
        entries.append(car(90, level: 1, checkedIn: false))
        entries.append(car(91, level: 2, weight: nil, override: true))
        entries.append(car(92, level: 3, withdrawn: true))
        return entries
    }

    @Test(arguments: [Grouping.separate, .mixed], [2, 3, 4])
    func summaryMatchesTheFullBuild(grouping: Grouping, lanes: Int) throws {
        let shapes = [[0, 0, 0, 0], [1, 0, 0, 0], [5, 1, 0, 2], [3, 3, 3, 3], [0, 0, 0, 1]]
        for counts in shapes {
            let entries = cars(counts)
            let s = settings(grouping, lanes: lanes)
            let plan = try HeatPlan.build(entries: entries, levels: levels, settings: s, seed: 7)
            let summary = try HeatPlan.summarize(entries: entries, levels: levels, settings: s)
            #expect(summary.totalHeats == plan.heats.count, "\(counts)")
            #expect(summary.excluded == plan.excluded, "\(counts)")
            #expect(summary.overridden == plan.overridden, "\(counts)")
        }
    }

    @Test func openClassOffIsExcludedLikeTheBuild() throws {
        let entries = cars([2, 0, 0, 3])
        let s = settings(.mixed, open: false)
        let plan = try HeatPlan.build(entries: entries, levels: levels, settings: s, seed: 1)
        let summary = try HeatPlan.summarize(entries: entries, levels: levels, settings: s)
        #expect(summary.excluded == plan.excluded)
        #expect(summary.totalHeats == plan.heats.count)
    }

    @Test func anUnsupportedLaneCountIsRefused() {
        for lanes in [0, 1, 5] {
            #expect(throws: PlanError.unsupportedLaneCount(lanes)) {
                try HeatPlan.summarize(
                    entries: [], levels: levels, settings: settings(.mixed, lanes: lanes))
            }
        }
    }

    @Test func duplicateEntryIDsAreRefusedLikeTheBuild() {
        #expect(throws: PlanError.duplicateEntryID(EntryID(1))) {
            try HeatPlan.summarize(
                entries: [car(1, level: 1), car(1, level: 1)], levels: levels,
                settings: settings(.mixed))
        }
    }
}
