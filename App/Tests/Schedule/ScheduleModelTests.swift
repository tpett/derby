import DerbyCore
import DerbyEngine
import DerbyStore
import XCTest

@testable import DerbyApp

@MainActor
final class ScheduleModelTests: XCTestCase {
    private func separate(_ f: SettingsFixture) throws {
        try f.engine.updateSettings { $0.grouping = .separate }
    }

    func testTotalHeatsFollowsTheRosterAndSettingsBeforeAnythingIsBuilt() async throws {
        try await withSettingsFixture { f in
            let m = ScheduleModel(engine: f.engine)
            XCTAssertEqual(m.totalHeats, 0)
            try f.readyCars(5)
            try f.readyCar(20, level: 2)
            XCTAssertEqual(m.totalHeats, try f.engine.previewSchedule().totalHeats)
            let mixed = m.totalHeats
            XCTAssertGreaterThan(mixed, 0)
            m.setGrouping(.separate)
            XCTAssertEqual(m.totalHeats, try f.engine.previewSchedule().totalHeats)
            XCTAssertNotEqual(m.totalHeats, mixed)
            try f.engine.withdraw(f.entryID(number: 20))
            XCTAssertEqual(m.totalHeats, try f.engine.previewSchedule().totalHeats)
            XCTAssertTrue(m.sections.isEmpty)
        }
    }

    func testCarsThatAreNotReadyAreCountedAsLeftOut() async throws {
        try await withSettingsFixture { f in
            let m = ScheduleModel(engine: f.engine)
            try f.readyCars(4)
            try f.engine.addEntry(
                EntryDetails(
                    racerName: "Late", carName: "Car", levelID: LevelID(1), class: .official,
                    bodyType: .wood), carNumber: 50)
            XCTAssertEqual(m.leftOutCount, 1)
        }
    }

    func testCarsScheduledByOverrideAreNamedOnTheSetupCard() async throws {
        try await withSettingsFixture { f in
            let m = ScheduleModel(engine: f.engine)
            try f.readyCars(4)
            XCTAssertNil(m.overriddenText)
            let id = try f.engine.addEntry(
                EntryDetails(
                    racerName: "Late", carName: "Car", levelID: LevelID(1), class: .official,
                    bodyType: .wood), carNumber: 50)
            try f.engine.setOverrideReady(id, true, reason: "Judge")
            XCTAssertEqual(m.overriddenText, "Scheduled by override: #50 Late.")
            XCTAssertEqual(m.leftOutCount, 0)
        }
    }

    func testBuildIsBlockedUntilACarIsReady() async throws {
        try await withSettingsFixture { f in
            let m = ScheduleModel(engine: f.engine)
            XCTAssertEqual(m.buildBlocker, "No car is ready to race yet.")
            m.build()
            XCTAssertTrue(f.engine.snapshot.schedule.heats.isEmpty)
            try f.readyCars(4)
            XCTAssertNil(m.buildBlocker)
        }
    }

    func testBuildFillsTheTableShowsTheSeedAndOffersARebuild() async throws {
        try await withSettingsFixture { f in
            let m = ScheduleModel(engine: f.engine)
            try f.readyCars(4)
            XCTAssertEqual(m.buildLabel, "Build schedule")
            XCTAssertNil(m.seedText)
            m.build()
            XCTAssertEqual(f.engine.snapshot.schedule.heats.count, m.totalHeats)
            XCTAssertEqual(m.sections.flatMap(\.rows).count, m.totalHeats)
            XCTAssertEqual(m.buildLabel, "Rebuild schedule")
            let seed = try XCTUnwrap(f.engine.snapshot.schedule.seed)
            XCTAssertEqual(m.seedText, "Seed \(seed)")
        }
    }

    func testBuildIsLockedAfterTheFirstAcceptedHeatWithTheReasonShown() async throws {
        try await withSettingsFixture { f in
            let m = ScheduleModel(engine: f.engine)
            try f.readyCars(4)
            try f.startRacing()
            XCTAssertEqual(m.buildBlocker, "Locked once the first heat is accepted.")
            let before = f.engine.snapshot.schedule
            m.build()
            XCTAssertEqual(f.engine.snapshot.schedule, before)
            XCTAssertEqual(m.message?.text, "Locked once the first heat is accepted.")
            XCTAssertEqual(m.message?.isError, true)
        }
    }

    func testGroupingAndLanesAreLockedAfterRacingWithTheReason() async throws {
        try await withSettingsFixture { f in
            let m = ScheduleModel(engine: f.engine)
            XCTAssertNil(m.settingsBlocker)
            try f.readyCars(4)
            try f.startRacing()
            XCTAssertEqual(m.settingsBlocker, "Locked once the first heat is accepted.")
            m.setGrouping(.separate)
            m.setLaneCount(3)
            XCTAssertEqual(f.engine.snapshot.settings.grouping, .mixed)
            XCTAssertEqual(f.engine.snapshot.settings.laneCount, 4)
        }
    }

    func testGroupingAndLanesChangeTheStoredSettings() async throws {
        try await withSettingsFixture { f in
            let m = ScheduleModel(engine: f.engine)
            for count in 2...4 {
                m.setLaneCount(count)
                XCTAssertEqual(f.engine.snapshot.settings.laneCount, count)
                XCTAssertEqual(m.laneCount, count)
            }
            for grouping in Grouping.allCases {
                m.setGrouping(grouping)
                XCTAssertEqual(f.engine.snapshot.settings.grouping, grouping)
            }
        }
    }

    func testLevelsMoveUpAndDownAndEdgesExplainThemselves() async throws {
        try await withSettingsFixture { f in
            try separate(f)
            try f.readyCars(2, level: 1)
            try f.readyCars(2, level: 2, from: 10)
            let m = ScheduleModel(engine: f.engine)
            m.build()
            XCTAssertEqual(m.sections.map(\.title), ["Foxes", "Hawks"])
            XCTAssertEqual(m.moveBlocker(LevelID(1), .up), "Already first.")
            XCTAssertNil(m.moveBlocker(LevelID(1), .down))
            XCTAssertEqual(m.moveBlocker(LevelID(2), .down), "Already last.")
            m.moveLevel(LevelID(2), .up)
            XCTAssertEqual(m.sections.map(\.title), ["Hawks", "Foxes"])
            XCTAssertEqual(m.moveBlocker(LevelID(2), .up), "Already first.")
            m.moveLevel(LevelID(2), .down)
            XCTAssertEqual(m.sections.map(\.title), ["Foxes", "Hawks"])
        }
    }

    func testMovingALevelStepsPastLevelsThatHaveNoHeats() async throws {
        try await withSettingsFixture { f in
            try separate(f)
            try f.readyCars(2, level: 1)
            try f.readyCars(2, level: 4, from: 10)
            let m = ScheduleModel(engine: f.engine)
            m.build()
            XCTAssertEqual(m.sections.map(\.levelID), [LevelID(1), LevelID(4)])
            m.moveLevel(LevelID(4), .up)
            XCTAssertEqual(m.sections.map(\.levelID), [LevelID(4), LevelID(1)])
            XCTAssertNil(m.message)
            m.moveLevel(LevelID(1), .up)
            XCTAssertEqual(m.sections.map(\.levelID), [LevelID(1), LevelID(4)])
            XCTAssertEqual(m.moveBlocker(LevelID(2), .up), "That level has no heats.")
        }
    }

    func testThePreviewIsComputedOncePerRosterAndSettingsState() async throws {
        try await withSettingsFixture { f in
            try f.readyCars(4)
            let m = ScheduleModel(engine: f.engine)
            _ = m.totalHeats
            _ = m.totalHeats
            _ = m.leftOutCount
            XCTAssertEqual(m.previewComputations, 1)
            try f.readyCar(9)
            XCTAssertEqual(m.totalHeats, try f.engine.previewSchedule().totalHeats)
            _ = m.leftOutCount
            XCTAssertEqual(m.previewComputations, 2)
            m.setGrouping(.separate)
            _ = m.totalHeats
            XCTAssertEqual(m.previewComputations, 3)
            try f.engine.withdraw(f.entryID(number: 9))
            _ = m.totalHeats
            XCTAssertEqual(m.previewComputations, 4)
            _ = m.totalHeats
            XCTAssertEqual(m.previewComputations, 4)
        }
    }

    func testLaneHeadingsFollowTheLaneCount() async throws {
        try await withSettingsFixture { f in
            let m = ScheduleModel(engine: f.engine)
            for count in 2...4 {
                m.setLaneCount(count)
                XCTAssertEqual(m.laneHeadings, (1...count).map { "Lane \($0)" })
            }
        }
    }

    func testAnUnnumberedCarKeepsItsLaneWhenTheHeatIsSavedUnchanged() async throws {
        try await withSettingsFixture { f in
            try f.readyCars(3)
            let loose = try f.readyUnnumberedCar()
            let m = ScheduleModel(engine: f.engine)
            m.build()
            let heat = try XCTUnwrap(f.engine.snapshot.schedule.heats.first)
            let lane = try XCTUnwrap(heat.lanes.firstIndex(of: loose))
            m.beginEdit(heat.id)
            XCTAssertEqual(m.editText(lane), "")
            XCTAssertEqual(m.editPlaceholder(lane), "No number")
            XCTAssertNil(m.editBlocker)
            m.saveEdit()
            XCTAssertTrue(m.pendingEditWarnings.isEmpty)
            XCTAssertNil(m.editingHeat)
            XCTAssertEqual(
                f.engine.snapshot.schedule.heats.first { $0.id == heat.id }?.lanes, heat.lanes)
        }
    }

    func testAnUnnumberedCarStaysPutWhileOtherLanesAreEdited() async throws {
        try await withSettingsFixture { f in
            try f.readyCars(3)
            let loose = try f.readyUnnumberedCar()
            let m = ScheduleModel(engine: f.engine)
            m.build()
            let heat = try XCTUnwrap(f.engine.snapshot.schedule.heats.first)
            let numbered = heat.lanes.indices.filter { heat.lanes[$0] != loose && heat.lanes[$0] != nil }
            m.beginEdit(heat.id)
            let first = m.editText(numbered[0])
            m.setEditText(lane: numbered[0], text: m.editText(numbered[1]))
            m.setEditText(lane: numbered[1], text: first)
            m.saveEdit()
            m.confirmEdit()
            let after = try XCTUnwrap(f.engine.snapshot.schedule.heats.first { $0.id == heat.id })
            XCTAssertEqual(after.lanes.firstIndex(of: loose), heat.lanes.firstIndex(of: loose))
        }
    }

    func testClearingAnOccupiedLaneStillRemovesItsCar() async throws {
        try await withSettingsFixture { f in
            try f.readyCars(4)
            let m = ScheduleModel(engine: f.engine)
            m.build()
            let heat = try XCTUnwrap(f.engine.snapshot.schedule.heats.first)
            m.beginEdit(heat.id)
            m.setEditText(lane: 0, text: "")
            m.saveEdit()
            m.confirmEdit()
            let after = try XCTUnwrap(f.engine.snapshot.schedule.heats.first { $0.id == heat.id })
            XCTAssertNil(after.lanes[0])
        }
    }

    func testOneOffEntryResolvesNamesAndInsertsAHeatThatDoesNotCountByDefault() async throws {
        try await withSettingsFixture { f in
            try f.readyCars(4)
            let m = ScheduleModel(engine: f.engine)
            m.build()
            let before = f.engine.snapshot.schedule.heats.count
            m.setOneOff(lane: 0, text: "2")
            m.setOneOff(lane: 2, text: "3")
            XCTAssertEqual(
                m.oneOffInputs.slots[0], .car(f.entryID(number: 2), name: "Racer 2"))
            XCTAssertNil(m.oneOffBlocker)
            XCTAssertFalse(m.oneOffCounts)
            m.addOneOff()
            let heats = f.engine.snapshot.schedule.heats
            XCTAssertEqual(heats.count, before + 1)
            let added = try XCTUnwrap(heats.first { $0.kind == .oneOff })
            XCTAssertFalse(added.counts)
            XCTAssertEqual(added.lanes, [f.entryID(number: 2), nil, f.entryID(number: 3), nil])
            XCTAssertEqual(m.oneOffText(0), "")
            XCTAssertEqual(m.oneOffText(2), "")
        }
    }

    func testOneOffCanCount() async throws {
        try await withSettingsFixture { f in
            try f.readyCars(4)
            let m = ScheduleModel(engine: f.engine)
            m.build()
            m.setOneOff(lane: 1, text: "1")
            m.oneOffCounts = true
            m.addOneOff()
            XCTAssertEqual(f.engine.snapshot.schedule.heats.first { $0.kind == .oneOff }?.counts, true)
        }
    }

    func testOneOffWithABadLaneKeepsTheEntryAndWritesNothing() async throws {
        try await withSettingsFixture { f in
            try f.readyCars(4)
            let m = ScheduleModel(engine: f.engine)
            m.build()
            let before = f.engine.snapshot.schedule
            m.setOneOff(lane: 0, text: "1")
            m.setOneOff(lane: 1, text: "77")
            XCTAssertEqual(m.oneOffBlocker, "No car has that number.")
            m.addOneOff()
            XCTAssertEqual(f.engine.snapshot.schedule, before)
            XCTAssertEqual(m.oneOffText(0), "1")
            XCTAssertEqual(m.message?.isError, true)
        }
    }

    func testOneOffLanesFollowTheLaneCount() async throws {
        try await withSettingsFixture { f in
            let m = ScheduleModel(engine: f.engine)
            for count in 2...4 {
                m.setLaneCount(count)
                XCTAssertEqual(m.oneOffInputs.slots.count, count)
            }
            m.setOneOff(lane: 3, text: "1")
            m.setLaneCount(2)
            XCTAssertEqual(m.oneOffInputs.slots.count, 2)
        }
    }

    func testSkippingAndDeletingVoidAQueuedHeat() async throws {
        try await withSettingsFixture { f in
            try f.readyCars(8)
            let m = ScheduleModel(engine: f.engine)
            m.build()
            let ids = f.engine.snapshot.schedule.heats.map(\.id)
            m.skip(ids[0])
            m.delete(ids[1])
            let status = Dictionary(
                uniqueKeysWithValues: f.engine.snapshot.schedule.heats.map { ($0.id, $0.status) })
            XCTAssertEqual(status[ids[0]], .voided)
            XCTAssertEqual(status[ids[1]], .voided)
            m.delete(ids[1])
            XCTAssertEqual(m.message?.text, "Only a queued heat can be changed.")
        }
    }

    @discardableResult
    private func lateCar(_ f: SettingsFixture, number: Int = 50, name: String = "Late") throws -> EntryID {
        try f.engine.addEntry(
            EntryDetails(
                racerName: name, carName: "\(name) car", levelID: LevelID(1), class: .official,
                bodyType: .wood), carNumber: number)
    }

    func testBuildingWithCarsLeftOutAsksFirstAndWritesNothing() async throws {
        try await withSettingsFixture { f in
            let m = ScheduleModel(engine: f.engine)
            try f.readyCars(4)
            try lateCar(f)
            m.build()
            let review = try XCTUnwrap(m.buildReview)
            XCTAssertEqual(review.leftOut.map(\.number), [50])
            XCTAssertEqual(review.leftOut.map(\.racerName), ["Late"])
            XCTAssertEqual(review.leftOut.map(\.carName), ["Late car"])
            XCTAssertEqual(review.leftOut.map(\.reason), ["Not here"])
            XCTAssertTrue(f.engine.snapshot.schedule.heats.isEmpty)
            XCTAssertNil(f.engine.snapshot.schedule.seed)
        }
    }

    func testWithdrawnAndRemovedCarsAreNotOfferedAsLeftOut() async throws {
        try await withSettingsFixture { f in
            let m = ScheduleModel(engine: f.engine)
            try f.readyCars(4)
            try f.engine.withdraw(try f.readyCar(60))
            try f.engine.remove(try f.readyCar(61), reason: nil)
            m.build()
            XCTAssertNil(m.buildReview)
            XCTAssertFalse(f.engine.snapshot.schedule.heats.isEmpty)
        }
    }

    func testCancellingTheReviewLeavesAnExistingScheduleUntouched() async throws {
        try await withSettingsFixture { f in
            let m = ScheduleModel(engine: f.engine)
            try f.readyCars(4)
            m.build()
            let before = f.engine.snapshot.schedule
            try lateCar(f)
            m.build()
            XCTAssertNotNil(m.buildReview)
            m.cancelBuild()
            XCTAssertNil(m.buildReview)
            XCTAssertEqual(f.engine.snapshot.schedule, before)
        }
    }

    func testContinuingBuildsOnlyTheCarsThatAreReady() async throws {
        try await withSettingsFixture { f in
            let m = ScheduleModel(engine: f.engine)
            try f.readyCars(4)
            let late = try lateCar(f)
            m.build()
            m.continueBuild()
            XCTAssertNil(m.buildReview)
            let heats = f.engine.snapshot.schedule.heats
            XCTAssertFalse(heats.isEmpty)
            XCTAssertFalse(heats.flatMap(\.lanes).contains(late))
            XCTAssertNotNil(f.engine.snapshot.schedule.seed)
            XCTAssertEqual(m.message?.isError, false)
        }
    }

    func testACarMadeReadyWhileReviewingIsNotBuiltUntilTheListIsReviewedAgain() async throws {
        try await withSettingsFixture { f in
            let m = ScheduleModel(engine: f.engine)
            try f.readyCars(4)
            let late = try lateCar(f)
            m.build()
            try f.engine.setOverrideReady(late, true, reason: "Judge")
            m.continueBuild()
            XCTAssertNil(m.buildReview)
            XCTAssertTrue(f.engine.snapshot.schedule.heats.isEmpty)
            XCTAssertEqual(m.message?.isError, true)
        }
    }

    func testAnotherCarLeftOutWhileReviewingRefreshesTheListInsteadOfBuilding() async throws {
        try await withSettingsFixture { f in
            let m = ScheduleModel(engine: f.engine)
            try f.readyCars(4)
            try lateCar(f)
            m.build()
            try lateCar(f, number: 51, name: "Later")
            m.continueBuild()
            XCTAssertEqual(m.buildReview?.leftOut.map(\.number), [50, 51])
            XCTAssertEqual(m.buildReview?.notice, ScheduleModel.leftOutChanged)
            XCTAssertTrue(f.engine.snapshot.schedule.heats.isEmpty)
            m.continueBuild()
            XCTAssertNil(m.buildReview)
            XCTAssertFalse(f.engine.snapshot.schedule.heats.isEmpty)
        }
    }

    func testRacingStartingWhileReviewingStopsTheBuild() async throws {
        try await withSettingsFixture { f in
            let m = ScheduleModel(engine: f.engine)
            try f.readyCars(4)
            m.build()
            try lateCar(f)
            m.build()
            XCTAssertNotNil(m.buildReview)
            try f.startRacing()
            let before = f.engine.snapshot.schedule
            m.continueBuild()
            XCTAssertNil(m.buildReview)
            XCTAssertEqual(f.engine.snapshot.schedule, before)
            XCTAssertEqual(m.message?.text, "Locked once the first heat is accepted.")
        }
    }

    func testARestoredUnracedHeatReturnsToTheQueueWithItsLanesAndCountingFlag() async throws {
        try await withSettingsFixture { f in
            try f.readyCars(8)
            let m = ScheduleModel(engine: f.engine)
            m.oneOffCounts = true
            m.setOneOff(lane: 0, text: "1")
            m.setOneOff(lane: 1, text: "2")
            m.addOneOff()
            let heat = try XCTUnwrap(
                f.engine.snapshot.schedule.heats.first { $0.kind == .oneOff })
            m.skip(heat.id)
            let voided = try XCTUnwrap(m.sections.flatMap(\.rows).first { $0.id == heat.id })
            XCTAssertEqual(voided.status, .voided)
            XCTAssertTrue(voided.canRestore)
            m.restore(heat.id)
            let restored = try XCTUnwrap(
                f.engine.snapshot.schedule.heats.first { $0.id == heat.id })
            XCTAssertEqual(restored.status, .queued)
            XCTAssertEqual(restored.lanes, heat.lanes)
            XCTAssertTrue(restored.counts)
            XCTAssertEqual(m.message?.text, "Heat restored.")
            XCTAssertFalse(
                try XCTUnwrap(m.sections.flatMap(\.rows).first { $0.id == heat.id }).canRestore)
        }
    }

    func testRestoringAHeatThatIsNotVoidedIsRefusedWithAMessage() async throws {
        try await withSettingsFixture { f in
            try f.readyCars(8)
            let m = ScheduleModel(engine: f.engine)
            m.build()
            let heat = try XCTUnwrap(f.engine.snapshot.schedule.heats.first)
            m.restore(heat.id)
            XCTAssertEqual(m.message?.isError, true)
            XCTAssertEqual(f.engine.snapshot.schedule.heats.first?.status, .queued)
        }
    }

    func testEditingLanesLoadsCarNumbersAndAppliesACleanEdit() async throws {
        try await withSettingsFixture { f in
            try f.readyCars(5)
            let m = ScheduleModel(engine: f.engine)
            m.build()
            let heat = try XCTUnwrap(f.engine.snapshot.schedule.heats.first)
            m.beginEdit(heat.id)
            XCTAssertEqual(m.editingHeat, heat.id)
            let numbers = heat.lanes.map { id in
                id.flatMap { id in f.engine.snapshot.roster.first { $0.id == id }?.carNumber }
            }
            for (lane, number) in numbers.enumerated() {
                XCTAssertEqual(m.editText(lane), number.map(String.init) ?? "")
            }
            m.cancelEdit()
            XCTAssertNil(m.editingHeat)
        }
    }

    func testAnEditThatMakesACarMissALaneAsksBeforeWritingThenApplies() async throws {
        try await withSettingsFixture { f in
            try f.readyCars(4)
            let m = ScheduleModel(engine: f.engine)
            m.build()
            let heat = try XCTUnwrap(f.engine.snapshot.schedule.heats.first { $0.lanes.compactMap { $0 }.count >= 2 })
            let lanes = heat.lanes.indices.filter { heat.lanes[$0] != nil }
            m.beginEdit(heat.id)
            let first = m.editText(lanes[0])
            let second = m.editText(lanes[1])
            m.setEditText(lane: lanes[0], text: second)
            m.setEditText(lane: lanes[1], text: first)
            m.saveEdit()
            XCTAssertEqual(f.engine.snapshot.schedule.heats.first { $0.id == heat.id }?.lanes, heat.lanes)
            XCTAssertFalse(m.pendingEditWarnings.isEmpty)
            XCTAssertEqual(m.editingHeat, heat.id)
            m.confirmEdit()
            XCTAssertEqual(
                f.engine.snapshot.schedule.heats.first { $0.id == heat.id }?.lanes[lanes[0]],
                heat.lanes[lanes[1]])
            XCTAssertTrue(m.pendingEditWarnings.isEmpty)
            XCTAssertNil(m.editingHeat)
        }
    }

    func testDecliningTheWarningKeepsTheEditOpenAndWritesNothing() async throws {
        try await withSettingsFixture { f in
            try f.readyCars(4)
            let m = ScheduleModel(engine: f.engine)
            m.build()
            let heat = try XCTUnwrap(f.engine.snapshot.schedule.heats.first { $0.lanes.compactMap { $0 }.count >= 2 })
            let lanes = heat.lanes.indices.filter { heat.lanes[$0] != nil }
            m.beginEdit(heat.id)
            let first = m.editText(lanes[0])
            m.setEditText(lane: lanes[0], text: m.editText(lanes[1]))
            m.setEditText(lane: lanes[1], text: first)
            m.saveEdit()
            m.declineWarnings()
            XCTAssertTrue(m.pendingEditWarnings.isEmpty)
            XCTAssertEqual(m.editingHeat, heat.id)
            XCTAssertEqual(f.engine.snapshot.schedule.heats.first { $0.id == heat.id }?.lanes, heat.lanes)
        }
    }

    func testAWarningWhoseHeatChangedMeanwhileIsRefusedNotApplied() async throws {
        try await withSettingsFixture { f in
            try f.readyCars(8)
            let m = ScheduleModel(engine: f.engine)
            m.build()
            let heat = try XCTUnwrap(f.engine.snapshot.schedule.heats.first { $0.lanes.compactMap { $0 }.count >= 2 })
            let lanes = heat.lanes.indices.filter { heat.lanes[$0] != nil }
            m.beginEdit(heat.id)
            let first = m.editText(lanes[0])
            m.setEditText(lane: lanes[0], text: m.editText(lanes[1]))
            m.setEditText(lane: lanes[1], text: first)
            m.saveEdit()
            let other = try XCTUnwrap(f.engine.snapshot.schedule.heats.last { $0.id != heat.id })
            try f.engine.skipHeat(other.id)
            m.confirmEdit()
            XCTAssertEqual(f.engine.snapshot.schedule.heats.first { $0.id == heat.id }?.lanes, heat.lanes)
            XCTAssertEqual(
                m.message?.text, "The schedule changed while you were deciding. Edit the lanes again.")
            XCTAssertNil(m.editingHeat)
        }
    }

    func testEditingAHeatWithBadLanesIsBlockedBeforeTheEngine() async throws {
        try await withSettingsFixture { f in
            try f.readyCars(4)
            let m = ScheduleModel(engine: f.engine)
            m.build()
            let heat = try XCTUnwrap(f.engine.snapshot.schedule.heats.first)
            m.beginEdit(heat.id)
            m.setEditText(lane: 0, text: "99")
            XCTAssertEqual(m.editBlocker, "No car has that number.")
            m.saveEdit()
            XCTAssertEqual(f.engine.snapshot.schedule.heats.first { $0.id == heat.id }?.lanes, heat.lanes)
        }
    }

    func testOnlyAQueuedHeatCanBeEdited() async throws {
        try await withSettingsFixture { f in
            try f.readyCars(4)
            let m = ScheduleModel(engine: f.engine)
            m.build()
            let heat = try XCTUnwrap(f.engine.snapshot.schedule.heats.first)
            try f.engine.skipHeat(heat.id)
            m.beginEdit(heat.id)
            XCTAssertNil(m.editingHeat)
            XCTAssertEqual(m.message?.text, "Only a queued heat can be changed.")
        }
    }

    func testMakeUpHeatsAreAddedForALateCarByNumber() async throws {
        try await withSettingsFixture { f in
            try f.readyCars(4)
            let m = ScheduleModel(engine: f.engine)
            XCTAssertEqual(m.makeUpBlocker, "Build the schedule first.")
            m.build()
            XCTAssertEqual(m.makeUpBlocker, "Enter a car number.")
            let before = f.engine.snapshot.schedule.heats.count
            try f.readyCar(9)
            m.makeUpText = "9"
            XCTAssertNil(m.makeUpBlocker)
            m.scheduleMakeUps()
            XCTAssertGreaterThan(f.engine.snapshot.schedule.heats.count, before)
            XCTAssertEqual(m.makeUpText, "")
        }
    }

    func testMakeUpForAnUnknownCarIsBlocked() async throws {
        try await withSettingsFixture { f in
            try f.readyCars(4)
            let m = ScheduleModel(engine: f.engine)
            m.build()
            m.makeUpText = "99"
            XCTAssertEqual(m.makeUpBlocker, "No car has that number.")
            let before = f.engine.snapshot.schedule
            m.scheduleMakeUps()
            XCTAssertEqual(f.engine.snapshot.schedule, before)
        }
    }
}
