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
    @Test func separateGivesOneGroupPerLevelInOrderThenOpen() {
        let plan = HeatPlan.build(
            entries: roster, levels: levels, settings: settings(.separate), seed: 1)
        #expect(plan.groups.map(\.key) == ["level-1", "level-2", "level-3", "open"])
        #expect(
            plan.groups.map(\.entries) == [
                [EntryID(1), EntryID(2)], [EntryID(3)], [EntryID(4), EntryID(5)],
                [EntryID(6), EntryID(7)],
            ])
    }

    @Test func separateFollowsOperatorLevelOrder() {
        var reordered = levels
        reordered[0].sortOrder = 2
        reordered[2].sortOrder = 0
        let plan = HeatPlan.build(
            entries: roster, levels: reordered, settings: settings(.separate), seed: 1)
        #expect(plan.groups.map(\.key) == ["level-3", "level-2", "level-1", "open"])
    }

    @Test func mixedGivesOneOfficialGroupThenOpen() {
        let plan = HeatPlan.build(
            entries: roster, levels: levels, settings: settings(.mixed), seed: 1)
        #expect(plan.groups.map(\.key) == ["official", "open"])
        #expect(plan.groups[0].entries == (1...5).map { EntryID($0) })
    }

    @Test(arguments: [Grouping.separate, .mixed])
    func openIsLastEvenWhenListedFirst(grouping: Grouping) {
        let plan = HeatPlan.build(
            entries: roster.reversed(), levels: levels, settings: settings(grouping), seed: 1)
        #expect(plan.groups.last?.key == "open")
        #expect(plan.groups.dropLast().allSatisfy { $0.key != "open" })
        #expect(plan.heats.last?.groupKey == "open")
    }

    @Test func openCarWithALevelStaysInOpen() {
        let entries = [car(1, level: 1), car(2, level: 1, class: .open)]
        let plan = HeatPlan.build(
            entries: entries, levels: levels, settings: settings(.separate), seed: 1)
        #expect(plan.groups.map(\.key) == ["level-1", "open"])
        #expect(plan.groups[1].entries == [EntryID(2)])
    }

    @Test func emptyGroupsAreOmitted() {
        let plan = HeatPlan.build(
            entries: [car(1, level: 2)], levels: levels, settings: settings(.separate), seed: 1)
        #expect(plan.groups.map(\.key) == ["level-2"])
    }

    @Test func noEntriesGivesEmptyPlan() {
        let plan = HeatPlan.build(entries: [], levels: levels, settings: settings(.mixed), seed: 1)
        #expect(plan.groups.isEmpty && plan.heats.isEmpty && plan.excluded.isEmpty)
    }

    @Test func openClassDisabledExcludesOpenCars() {
        let plan = HeatPlan.build(
            entries: roster, levels: levels, settings: settings(.mixed, open: false), seed: 1)
        #expect(plan.groups.map(\.key) == ["official"])
        #expect(plan.excluded.map(\.entryID) == [EntryID(6), EntryID(7)])
        #expect(plan.excluded.allSatisfy { $0.reason == .openClassDisabled })
    }

    @Test func officialCarWithUnknownOrDisabledLevelIsExcluded() {
        var lv = levels
        lv[1].enabled = false
        let entries = [car(1, level: 1), car(2, level: 2), car(3, level: 99), car(4, level: nil)]
        let plan = HeatPlan.build(
            entries: entries, levels: lv, settings: settings(.separate), seed: 1)
        #expect(plan.groups.map(\.key) == ["level-1"])
        #expect(plan.excluded.map(\.entryID) == [EntryID(2), EntryID(3), EntryID(4)])
        #expect(plan.excluded.allSatisfy { $0.reason == .noRacingLevel })
    }
}

@Suite struct HeatPlanExclusionTests {
    @Test func listsEveryNotReadyCarWithItsChip() {
        let entries = [
            car(1, level: 1),
            car(2, level: 1, checkedIn: false),
            car(3, level: 1, weight: nil),
            car(4, level: 1, weight: 501),
            car(5, level: 1, inspection: .none),
            car(6, level: 1, inspection: .failed),
        ]
        let plan = HeatPlan.build(
            entries: entries, levels: levels, settings: settings(.mixed), seed: 1)
        #expect(plan.groups[0].entries == [EntryID(1)])
        #expect(plan.excluded.map(\.entryID) == (2...6).map { EntryID($0) })
        #expect(
            plan.excluded.map(\.reason) == [
                .status(.notHere), .status(.needsWeighIn), .status(.overLimit),
                .status(.needsInspection), .status(.failedInspection),
            ])
    }

    @Test func openCarOnlyNeedsToBePresent() {
        let entries = [
            car(1, level: nil, class: .open, weight: nil, inspection: .none),
            car(2, level: nil, class: .open, checkedIn: false),
        ]
        let plan = HeatPlan.build(
            entries: entries, levels: levels, settings: settings(.mixed), seed: 1)
        #expect(plan.groups.map(\.entries) == [[EntryID(1)]])
        #expect(plan.excluded.map(\.entryID) == [EntryID(2)])
    }

    @Test func overriddenCarIsScheduledAndReported() {
        let entries = [car(1, level: 1), car(2, level: 1, checkedIn: false, override: true)]
        let plan = HeatPlan.build(
            entries: entries, levels: levels, settings: settings(.mixed), seed: 1)
        #expect(plan.groups[0].entries == [EntryID(1), EntryID(2)])
        #expect(plan.overridden == [EntryID(2)])
        #expect(plan.excluded.isEmpty)
    }

    @Test func withdrawnAndRemovedCarsAreNeitherScheduledNorListed() {
        var removed = car(2, level: 1)
        removed.removedAt = Date(timeIntervalSince1970: 3)
        let entries = [car(1, level: 1), removed, car(3, level: 1, withdrawn: true)]
        let plan = HeatPlan.build(
            entries: entries, levels: levels, settings: settings(.mixed), seed: 1)
        #expect(plan.groups[0].entries == [EntryID(1)])
        #expect(plan.excluded.isEmpty)
    }
}

@Suite struct HeatPlanHeatsTests {
    @Test(arguments: [Grouping.separate, .mixed])
    func sequencesAreContiguousFromOneAndHeatsAreScheduledMainCounting(grouping: Grouping) {
        let plan = HeatPlan.build(
            entries: roster, levels: levels, settings: settings(grouping), seed: 5)
        #expect(plan.heats.map(\.sequence) == Array(1...plan.heats.count))
        #expect(plan.heats.allSatisfy { $0.stage == .main && $0.kind == .scheduled && $0.counts })
        #expect(plan.heats.allSatisfy { $0.lanes.count == 4 })
    }

    @Test func heatCountIsSumOfGroupRotations() {
        let plan = HeatPlan.build(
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
    func everyCarRunsEachLaneExactlyOnce(grouping: Grouping, lanes: Int) {
        let plan = HeatPlan.build(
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

    @Test func sameSeedReproducesAndSeedIsStored() {
        let a = HeatPlan.build(entries: roster, levels: levels, settings: settings(.mixed), seed: 3)
        let b = HeatPlan.build(
            entries: roster.reversed(), levels: levels, settings: settings(.mixed), seed: 3)
        #expect(a == b)
        #expect(a.seed == 3)
    }
}

@Suite struct HeatPlanLockTests {
    @Test func canRebuildBeforeAnyAcceptedHeat() {
        #expect(HeatPlan.canRebuild(heats: []))
        let heats = [
            Heat(id: 1, sequence: 1, status: .done, hasAcceptedRuns: false),
            Heat(id: 2, sequence: 2, status: .staged),
            Heat(id: 3, sequence: 3, status: .voided),
        ]
        #expect(HeatPlan.canRebuild(heats: heats))
    }

    @Test(arguments: HeatStatus.allCases)
    func lockedOnceAnyHeatHasAcceptedRuns(status: HeatStatus) {
        let heats = [
            Heat(id: 1, sequence: 1),
            Heat(id: 2, sequence: 2, status: status, hasAcceptedRuns: true),
        ]
        #expect(!HeatPlan.canRebuild(heats: heats))
    }

    @Test(arguments: [HeatKind.scheduled, .oneOff], [HeatStage.main, .runoff, .champion])
    func lockedByAcceptedHeatOfAnyKindOrStage(kind: HeatKind, stage: HeatStage) {
        let heats = [Heat(id: 1, stage: stage, kind: kind, sequence: 1, hasAcceptedRuns: true)]
        #expect(!HeatPlan.canRebuild(heats: heats))
    }
}

@Suite struct HeatPlanMakeUpTests {
    @Test func lateArrivalGetsOneCountingOneOffHeatPerMissingLane() {
        let heats = HeatPlan.makeUpHeats(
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

    @Test func onlyLanesStillNeededAreFilled() {
        let heats = HeatPlan.makeUpHeats(
            for: EntryID(8), groupKey: "level-2", laneCount: 4, countedLanes: [1, 3],
            firstSequence: 5)
        #expect(
            heats.map(\.lanes) == [
                [nil, EntryID(8), nil, nil], [nil, nil, nil, EntryID(8)],
            ])
        #expect(heats.map(\.sequence) == [5, 6])
    }

    @Test func nothingNeededGivesNoHeats() {
        #expect(
            HeatPlan.makeUpHeats(
                for: EntryID(8), groupKey: "open", laneCount: 3, countedLanes: [1, 2, 3],
                firstSequence: 1
            ).isEmpty)
    }

    @Test func lanesOutsideTheTrackAreIgnored() {
        let heats = HeatPlan.makeUpHeats(
            for: EntryID(8), groupKey: "open", laneCount: 2, countedLanes: [0, 1, 7],
            firstSequence: 1)
        #expect(heats.map(\.lanes) == [[nil, EntryID(8)]])
    }
}
