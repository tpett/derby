import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class RaceControlPromptTests: XCTestCase {
    private func accept(_ m: RaceControlModel, _ outcomes: [Int: LaneOutcome]) async {
        await m.stageNext()
        for lane in 1...4 {
            if let outcome = outcomes[lane] {
                m.setOutcome(lane: lane, outcome)
            } else {
                m.setTime(lane: lane, "3.\(lane)")
            }
        }
        m.accept()
    }

    func testAFirstJumpedRailOffersToRerunTheHeatAndConfirmingBuildsTheOneOff() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await accept(m, [2: .jumpedRail])
            let prompt = try XCTUnwrap(m.prompts.first)
            XCTAssertEqual(m.prompts.count, 1)
            XCTAssertEqual(prompt.lane, 2)
            XCTAssertEqual(prompt.confirmLabel, "Re-run heat")
            XCTAssertTrue(prompt.text.contains("jumped rail"), prompt.text)
            m.confirm(prompt)
            XCTAssertTrue(m.prompts.isEmpty)
            let made = try XCTUnwrap(f.heats.first { $0.kind == .oneOff })
            XCTAssertEqual(made.lanes, f.heats[0].lanes)
            XCTAssertEqual(f.heats.filter { $0.kind == .oneOff }.count, 1)
        }
    }

    func testKeepingTheResultAsIsDismissesThePromptAndItStaysDismissed() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await accept(m, [2: .jumpedRail])
            m.keepAsIs(try XCTUnwrap(m.prompts.first))
            XCTAssertTrue(m.prompts.isEmpty)
            m.refreshPrompts()
            XCTAssertTrue(m.prompts.isEmpty)
            XCTAssertNil(f.heats.first { $0.kind == .oneOff })
        }
    }

    func testDisabledOffersToRemoveTheCar() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await accept(m, [3: .disabled])
            let prompt = try XCTUnwrap(m.prompts.first)
            XCTAssertEqual(prompt.confirmLabel, "Remove car")
            let car = try XCTUnwrap(f.heats[0].lanes[2])
            m.confirm(prompt)
            XCTAssertNotNil(f.engine.snapshot.roster.first { $0.id == car }?.removedAt)
            XCTAssertTrue(m.prompts.isEmpty)
        }
    }

    func testASecondJumpedRailOffersToRemoveTheCarAndRerunTheOthers() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await accept(m, [2: .jumpedRail])
            m.confirm(try XCTUnwrap(m.prompts.first))
            await accept(m, [2: .jumpedRail])
            let prompt = try XCTUnwrap(m.prompts.first)
            XCTAssertEqual(prompt.confirmLabel, "Remove car and re-run the others")
            let car = try XCTUnwrap(f.heats[0].lanes[1])
            m.confirm(prompt)
            XCTAssertNotNil(f.engine.snapshot.roster.first { $0.id == car }?.removedAt)
            let others = f.heats.filter { $0.kind == .oneOff }.last
            XCTAssertEqual(others?.lanes.compactMap { $0 }.count, 3)
        }
    }

    func testACleanResultOffersNoPrompt() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await m.stageAndAccept()
            XCTAssertTrue(m.prompts.isEmpty)
        }
    }

    func testAPromptForAnOlderHeatIsNotOfferedOnceANewerHeatIsAccepted() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await accept(m, [2: .jumpedRail])
            XCTAssertEqual(m.prompts.count, 1)
            await m.stageAndAccept()
            XCTAssertTrue(m.prompts.isEmpty)
        }
    }

    func testAStalePromptIsRefusedWithAMessageAndChangesNothing() async throws {
        try await withSettingsFixture { f in
            let m = try f.raceModel()
            await accept(m, [3: .disabled])
            let prompt = try XCTUnwrap(m.prompts.first)
            let car = try XCTUnwrap(f.heats[0].lanes[2])
            try f.engine.editRun(heat: f.heats[0].id, lane: 3, time: "3.3", outcome: .finished)
            m.confirm(prompt)
            XCTAssertEqual(m.message?.isError, true)
            XCTAssertNil(f.engine.snapshot.roster.first { $0.id == car }?.removedAt)
        }
    }
}
