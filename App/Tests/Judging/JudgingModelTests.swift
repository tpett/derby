import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class JudgingModelTests: XCTestCase {
    func testTheFirstGroupIsSelectedAndFollowsTheRoster() async throws {
        try await withSettingsFixture { f in
            let model = JudgingModel(engine: f.engine)
            XCTAssertNil(model.group)
            try f.car(1, level: 2)
            XCTAssertEqual(model.selectedLevel, .only(LevelID(2)))
            XCTAssertEqual(model.group?.rows.count, 4)
        }
    }

    func testSelectingALevelAndBodyTypeShowsThatGroup() async throws {
        try await withSettingsFixture { f in
            try f.car(1, level: 1, body: .wood)
            try f.car(2, level: 1, body: .printed)
            try f.car(3, level: 2, body: .wood)
            let model = JudgingModel(engine: f.engine)
            model.selectLevel(.only(LevelID(1)))
            model.selectBody(.only(.printed))
            XCTAssertEqual(model.group?.label, "\(f.engine.snapshot.levels[0].name), 3D-Printed/CNC")
            model.selectLevel(.only(LevelID(2)))
            XCTAssertEqual(model.selectedBody, .only(.wood))
        }
    }

    func testAGroupThatDisappearsFallsBackToAnOfferedOne() async throws {
        try await withSettingsFixture { f in
            let a = try f.car(1, level: 1)
            try f.car(2, level: 2)
            let model = JudgingModel(engine: f.engine)
            model.selectLevel(.only(LevelID(1)))
            try f.moveToOpen(a)
            XCTAssertEqual(model.selectedLevel, .only(LevelID(2)))
        }
    }

    func testAddingAJudgeTrimsTheNameAndClearsTheField() async throws {
        try await withSettingsFixture { f in
            let model = JudgingModel(engine: f.engine)
            model.newJudgeName = "  Dana  "
            model.addJudge()
            XCTAssertEqual(f.engine.snapshot.judging.judges.map(\.name), ["Dana"])
            XCTAssertEqual(model.newJudgeName, "")
            XCTAssertNil(model.message)
        }
    }

    func testABlankJudgeNameIsReportedAndKept() async throws {
        try await withSettingsFixture { f in
            let model = JudgingModel(engine: f.engine)
            model.newJudgeName = "   "
            XCTAssertNotNil(model.addJudgeBlocker)
            model.addJudge()
            XCTAssertEqual(model.message?.text, "Enter the judge's name.")
            XCTAssertEqual(model.message?.isError, true)
            XCTAssertTrue(f.engine.snapshot.judging.judges.isEmpty)
        }
    }

    func testRemovingAJudgeWithoutVotesIsImmediate() async throws {
        try await withSettingsFixture { f in
            let panel = try f.judges(2)
            let model = JudgingModel(engine: f.engine)
            model.removeJudge(panel[0])
            XCTAssertNil(model.pendingRemoval)
            XCTAssertEqual(f.engine.snapshot.judging.judges.map(\.id), [panel[1]])
        }
    }

    func testRemovingAJudgeWhoVotedAsksFirstAndWritesNothing() async throws {
        try await withSettingsFixture { f in
            let car = try f.car(1)
            let panel = try f.judges(1)
            try f.engine.castVote(judge: panel[0], key: creativeWoodL1, entry: car)
            let model = JudgingModel(engine: f.engine)
            model.removeJudge(panel[0])
            XCTAssertEqual(model.pendingRemoval?.voteCount, 1)
            XCTAssertEqual(
                model.removalPrompt, "Remove Judge 1? Their 1 vote will be deleted.")
            XCTAssertEqual(f.engine.snapshot.judging.judges.count, 1)
            XCTAssertEqual(f.engine.snapshot.judging.votes.count, 1)
        }
    }

    func testConfirmingTheRemovalDeletesTheJudgeAndVotes() async throws {
        try await withSettingsFixture { f in
            let car = try f.car(1)
            let panel = try f.judges(2)
            try f.engine.castVote(judge: panel[0], key: creativeWoodL1, entry: car)
            try f.engine.castVote(judge: panel[0], key: patrioticWoodL1, entry: car)
            let model = JudgingModel(engine: f.engine)
            model.removeJudge(panel[0])
            XCTAssertEqual(
                model.removalPrompt, "Remove Judge 1? Their 2 votes will be deleted.")
            model.confirmRemoval()
            XCTAssertNil(model.pendingRemoval)
            XCTAssertEqual(f.engine.snapshot.judging.judges.map(\.id), [panel[1]])
            XCTAssertTrue(f.engine.snapshot.judging.votes.isEmpty)
        }
    }

    func testCancellingTheRemovalKeepsEverything() async throws {
        try await withSettingsFixture { f in
            let car = try f.car(1)
            let panel = try f.judges(1)
            try f.engine.castVote(judge: panel[0], key: creativeWoodL1, entry: car)
            let model = JudgingModel(engine: f.engine)
            model.removeJudge(panel[0])
            model.cancelRemoval()
            XCTAssertNil(model.pendingRemoval)
            XCTAssertEqual(f.engine.snapshot.judging.votes.count, 1)
        }
    }

    func testAStaleRemovalIsRefusedAndNothingIsDeleted() async throws {
        try await withSettingsFixture { f in
            let car = try f.car(1)
            let other = try f.car(2)
            let panel = try f.judges(1)
            try f.engine.castVote(judge: panel[0], key: creativeWoodL1, entry: car)
            let model = JudgingModel(engine: f.engine)
            model.removeJudge(panel[0])
            try f.engine.castVote(judge: panel[0], key: creativeWoodL1, entry: other)
            model.confirmRemoval()
            XCTAssertNil(model.pendingRemoval)
            XCTAssertEqual(model.message?.isError, true)
            XCTAssertEqual(
                model.message?.text, "This judge's votes changed. Remove the judge again.")
            XCTAssertEqual(f.engine.snapshot.judging.judges.count, 1)
            XCTAssertEqual(f.engine.snapshot.judging.votes.map(\.entry), [other])
        }
    }

    func testVotingReplacesAndClearsABallot() async throws {
        try await withSettingsFixture { f in
            let a = try f.car(1)
            let b = try f.car(2)
            let panel = try f.judges(1)
            let model = JudgingModel(engine: f.engine)
            model.vote(judge: panel[0], key: creativeWoodL1, entry: a)
            model.vote(judge: panel[0], key: creativeWoodL1, entry: b)
            XCTAssertEqual(f.engine.snapshot.judging.votes.map(\.entry), [b])
            model.vote(judge: panel[0], key: creativeWoodL1, entry: nil)
            XCTAssertTrue(f.engine.snapshot.judging.votes.isEmpty)
            XCTAssertNil(model.message)
        }
    }

    func testAVoteTheEngineRefusesIsReported() async throws {
        try await withSettingsFixture { f in
            try f.car(1)
            let outsider = try f.car(2, level: 2)
            let panel = try f.judges(1)
            let model = JudgingModel(engine: f.engine)
            model.vote(judge: panel[0], key: creativeWoodL1, entry: outsider)
            XCTAssertEqual(model.message?.text, "That car is not in this award's group.")
            XCTAssertTrue(f.engine.snapshot.judging.votes.isEmpty)
        }
    }

    func testRulingAndDirectWinnerRecordTheCarAndClearingRemovesIt() async throws {
        try await withSettingsFixture { f in
            let a = try f.car(1)
            let b = try f.car(2)
            let model = JudgingModel(engine: f.engine)
            model.rule(key: creativeWoodL1, entry: a)
            XCTAssertEqual(f.engine.snapshot.judging.rulings.map(\.entry), [a])
            model.recordWinner(key: creativeWoodL1, entry: b)
            XCTAssertEqual(f.engine.snapshot.judging.rulings.map(\.entry), [b])
            model.clearRuling(key: creativeWoodL1)
            XCTAssertTrue(f.engine.snapshot.judging.rulings.isEmpty)
        }
    }

    func testRulingOnAnAwardTheVotesDecidedIsReported() async throws {
        try await withSettingsFixture { f in
            let a = try f.car(1)
            let b = try f.car(2)
            let panel = try f.judges(1)
            try f.engine.castVote(judge: panel[0], key: creativeWoodL1, entry: a)
            let model = JudgingModel(engine: f.engine)
            model.rule(key: creativeWoodL1, entry: b)
            XCTAssertEqual(model.message?.text, "The judges' votes already decided this award.")
            XCTAssertTrue(f.engine.snapshot.judging.rulings.isEmpty)
        }
    }

    func testClearingAFlaggedVoteRemovesItFromTheEvent() async throws {
        try await withSettingsFixture { f in
            let car = try f.car(1)
            try f.car(2)
            let panel = try f.judges(1)
            try f.engine.castVote(judge: panel[0], key: creativeWoodL1, entry: car)
            try f.moveToOpen(car)
            let model = JudgingModel(engine: f.engine)
            let flag = try XCTUnwrap(model.board.flags.first)
            model.clear(flag)
            XCTAssertTrue(f.engine.snapshot.judging.votes.isEmpty)
            XCTAssertTrue(model.board.flags.isEmpty)
        }
    }

    func testClearingAFlaggedRulingRemovesIt() async throws {
        try await withSettingsFixture { f in
            let car = try f.car(1)
            try f.car(2)
            try f.engine.setRuling(key: creativeWoodL1, entry: car)
            try f.moveToOpen(car)
            let model = JudgingModel(engine: f.engine)
            model.clear(try XCTUnwrap(model.board.flags.first))
            XCTAssertTrue(f.engine.snapshot.judging.rulings.isEmpty)
        }
    }
}
