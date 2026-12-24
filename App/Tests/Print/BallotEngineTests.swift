import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class BallotEngineTests: XCTestCase {
    func testBallotsFollowTheEngineSnapshotAndTheEventTitle() async throws {
        try await withSettingsFixture { f in
            let withdrawn = try f.car(1)
            try f.car(nil)
            try f.car(7, open: true)
            try f.engine.withdraw(withdrawn)
            let panel = try f.judges(3)
            let model = JudgingModel(engine: f.engine)
            XCTAssertNil(model.ballotBlocker)
            let pages = model.ballotPages
            XCTAssertEqual(pages.map(\.judge), panel.indices.map { "Judge \($0 + 1)" })
            XCTAssertEqual(pages.map(\.title), Array(repeating: f.engine.snapshot.event.title, count: 3))
            XCTAssertEqual(pages[0].cars.map(\.number), ["1", ""])
        }
    }

    func testWithoutJudgesTheBlockerSaysSoAndNothingPrints() async throws {
        try await withSettingsFixture { f in
            try f.car(1)
            let model = JudgingModel(engine: f.engine)
            XCTAssertEqual(model.ballotBlocker, "Add a judge to print ballots.")
            XCTAssertTrue(model.ballotPages.isEmpty)
        }
    }
}
