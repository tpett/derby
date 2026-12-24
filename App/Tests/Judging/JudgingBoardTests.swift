import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class JudgingBoardTests: XCTestCase {
    private func decideAllWood(_ f: SettingsFixture, level: Int64, judge: JudgeID, car: EntryID) throws {
        for award in DesignAward.allCases {
            try f.engine.castVote(
                judge: judge,
                key: AwardKey(award: award, level: .only(LevelID(level)), bodyType: .only(.wood)),
                entry: car)
        }
    }

    func testAnEventWithoutEligibleCarsHasNoGroups() async throws {
        try await withSettingsFixture { f in
            let board = JudgingBoard(f.engine.snapshot)
            XCTAssertTrue(board.levelTabs.isEmpty)
            XCTAssertNil(board.resolve(level: nil, body: nil))
        }
    }

    func testLevelTabsListLevelsThatHaveAwardsInLevelOrder() async throws {
        try await withSettingsFixture { f in
            try f.car(1, level: 2)
            try f.car(2, level: 1)
            let board = JudgingBoard(f.engine.snapshot)
            XCTAssertEqual(board.levelTabs.map(\.scope), [.only(LevelID(1)), .only(LevelID(2))])
            XCTAssertEqual(board.levelTabs.map(\.title), f.engine.snapshot.levels.prefix(2).map(\.name))
            XCTAssertEqual(board.levelTabs.map(\.total), [4, 4])
        }
    }

    func testALevelShowsACheckOnlyWhenEveryAwardAcrossItsBodyTypesIsDecided() async throws {
        try await withSettingsFixture { f in
            let car = try f.car(1)
            try f.car(2, body: .printed)
            let judge = try f.engine.addJudge("Judge 1")
            try decideAllWood(f, level: 1, judge: judge, car: car)
            var tab = try XCTUnwrap(JudgingBoard(f.engine.snapshot).levelTabs.first)
            XCTAssertEqual(tab.decided, 4)
            XCTAssertEqual(tab.total, 8)
            XCTAssertFalse(tab.isComplete)

            let printed = try XCTUnwrap(f.engine.snapshot.roster.first { $0.bodyType == .printed }).id
            for award in DesignAward.allCases {
                try f.engine.castVote(
                    judge: judge,
                    key: AwardKey(award: award, level: .only(LevelID(1)), bodyType: .only(.printed)),
                    entry: printed)
            }
            tab = try XCTUnwrap(JudgingBoard(f.engine.snapshot).levelTabs.first)
            XCTAssertTrue(tab.isComplete)
        }
    }

    func testRulingsAndDirectWinnersCountAsDecided() async throws {
        try await withSettingsFixture { f in
            let car = try f.car(1)
            try f.engine.recordWinner(key: creativeWoodL1, entry: car)
            let tab = try XCTUnwrap(JudgingBoard(f.engine.snapshot).levelTabs.first)
            XCTAssertEqual(tab.decided, 1)
            XCTAssertFalse(tab.isComplete)
        }
    }

    func testAnUndecidedLevelWithNoJudgesIsNeverComplete() async throws {
        try await withSettingsFixture { f in
            try f.car(1)
            let tab = try XCTUnwrap(JudgingBoard(f.engine.snapshot).levelTabs.first)
            XCTAssertEqual(tab.decided, 0)
            XCTAssertFalse(tab.isComplete)
        }
    }

    func testBodyTabsFollowTheSelectedLevel() async throws {
        try await withSettingsFixture { f in
            try f.car(1, level: 1, body: .wood)
            try f.car(2, level: 1, body: .printed)
            try f.car(3, level: 2, body: .printed)
            let board = JudgingBoard(f.engine.snapshot)
            XCTAssertEqual(board.bodyTabs(level: .only(LevelID(1))).map(\.scope), [.only(.wood), .only(.printed)])
            XCTAssertEqual(board.bodyTabs(level: .only(LevelID(2))).map(\.scope), [.only(.printed)])
            XCTAssertEqual(board.bodyTabs(level: .only(LevelID(2))).map(\.title), ["3D-Printed/CNC"])
            XCTAssertTrue(board.bodyTabs(level: .only(LevelID(5))).isEmpty)
        }
    }

    func testResolveFallsBackWhenTheSelectionIsNoLongerOffered() async throws {
        try await withSettingsFixture { f in
            try f.car(1, level: 1, body: .wood)
            try f.car(2, level: 2, body: .printed)
            let board = JudgingBoard(f.engine.snapshot)
            let gone = board.resolve(level: .only(LevelID(4)), body: .only(.wood))
            XCTAssertEqual(gone?.level, .only(LevelID(1)))
            XCTAssertEqual(gone?.body, .only(.wood))
            let wrongBody = board.resolve(level: .only(LevelID(2)), body: .only(.wood))
            XCTAssertEqual(wrongBody?.level, .only(LevelID(2)))
            XCTAssertEqual(wrongBody?.body, .only(.printed))
            let kept = board.resolve(level: .only(LevelID(2)), body: .only(.printed))
            XCTAssertEqual(kept?.level, .only(LevelID(2)))
        }
    }

    func testMergedLevelsAndBodyTypesGetCombinedLabels() async throws {
        try await withSettingsFixture { f in
            try f.car(1, level: 1)
            try f.car(2, level: 2, body: .printed)
            try f.engine.updateSettings {
                $0.mergeLevels = true
                $0.mergeBodyTypes = true
            }
            let board = JudgingBoard(f.engine.snapshot)
            XCTAssertEqual(board.levelTabs.map(\.title), ["All levels"])
            XCTAssertEqual(board.bodyTabs(level: .all).map(\.title), ["All body types"])
            let group = try XCTUnwrap(board.group(level: .all, body: .all))
            XCTAssertEqual(group.label, "All levels, All body types")
            XCTAssertEqual(group.rows.count, 4)
            XCTAssertEqual(group.rows[0].eligible.count, 2)
        }
    }

    func testRowsHaveOneCellPerJudgeInPanelOrder() async throws {
        try await withSettingsFixture { f in
            let a = try f.car(21)
            let b = try f.car(12)
            let panel = try f.judges(3)
            try f.engine.castVote(judge: panel[1], key: creativeWoodL1, entry: b)
            try f.engine.castVote(judge: panel[0], key: creativeWoodL1, entry: a)
            let group = try XCTUnwrap(
                JudgingBoard(f.engine.snapshot).group(level: .only(LevelID(1)), body: .only(.wood)))
            let row = try XCTUnwrap(group.rows.first { $0.key == creativeWoodL1 })
            XCTAssertEqual(row.cells.map(\.judge), panel)
            XCTAssertEqual(row.cells.map(\.entry), [a, b, nil])
            XCTAssertEqual(row.eligible.map(\.label), ["#12 Racer 12", "#21 Racer 21"])
        }
    }

    func testResultTextCoversMissingTieDecidedAndRuled() async throws {
        try await withSettingsFixture { f in
            let a = try f.car(21)
            let b = try f.car(12)
            let panel = try f.judges(3)
            @MainActor func expect(_ key: AwardKey, _ text: String, line: UInt = #line) throws {
                let group = try XCTUnwrap(
                    JudgingBoard(f.engine.snapshot).group(level: .only(LevelID(1)), body: .only(.wood)))
                let row = try XCTUnwrap(group.rows.first { $0.key == key })
                XCTAssertEqual(row.result, text, line: line)
            }
            try expect(creativeWoodL1, "3 votes missing")
            try f.engine.castVote(judge: panel[0], key: creativeWoodL1, entry: a)
            try expect(creativeWoodL1, "2 votes missing")
            try f.engine.castVote(judge: panel[1], key: creativeWoodL1, entry: a)
            try f.engine.castVote(judge: panel[2], key: creativeWoodL1, entry: a)
            try expect(creativeWoodL1, "#21 Racer 21 · 3 votes")

            try f.engine.castVote(judge: panel[0], key: patrioticWoodL1, entry: a)
            try f.engine.castVote(judge: panel[1], key: patrioticWoodL1, entry: b)
            try expect(patrioticWoodL1, "1 vote missing")
            try f.engine.castVote(judge: panel[2], key: patrioticWoodL1, entry: b)
            try expect(patrioticWoodL1, "#12 Racer 12 · 2 votes")
            try f.engine.castVote(judge: panel[2], key: patrioticWoodL1, entry: a)
            try f.engine.castVote(judge: panel[1], key: patrioticWoodL1, entry: a)
            try f.engine.clearVote(judge: panel[1], key: patrioticWoodL1)
            try f.engine.setRuling(key: patrioticWoodL1, entry: b)
            try expect(patrioticWoodL1, "#12 Racer 12 · Race Judge ruling")
        }
    }

    func testATieOffersOnlyTheTiedCarsToTheRaceJudge() async throws {
        try await withSettingsFixture { f in
            let a = try f.car(21)
            let b = try f.car(12)
            try f.car(7)
            let panel = try f.judges(2)
            try f.engine.castVote(judge: panel[0], key: creativeWoodL1, entry: a)
            try f.engine.castVote(judge: panel[1], key: creativeWoodL1, entry: b)
            let group = try XCTUnwrap(
                JudgingBoard(f.engine.snapshot).group(level: .only(LevelID(1)), body: .only(.wood)))
            let row = try XCTUnwrap(group.rows.first { $0.key == creativeWoodL1 })
            XCTAssertEqual(row.result, "Tie: #12 Racer 12, #21 Racer 21")
            XCTAssertEqual(Set(row.rulingChoices.map(\.id)), [a, b])
            XCTAssertEqual(row.eligible.count, 3)
            XCTAssertTrue(row.canRule)
        }
    }

    func testTheRaceJudgeMayRuleOnAnyUndecidedAwardButNotOneTheVotesDecided() async throws {
        try await withSettingsFixture { f in
            let a = try f.car(21)
            try f.car(12)
            let panel = try f.judges(3)
            var row = try creativeRow(f)
            XCTAssertTrue(row.canRule)
            XCTAssertEqual(row.rulingChoices.count, 2)
            XCTAssertFalse(row.canClearRuling)
            for judge in panel { try f.engine.castVote(judge: judge, key: creativeWoodL1, entry: a) }
            row = try creativeRow(f)
            XCTAssertFalse(row.canRule)
            XCTAssertNotNil(row.ruleBlocker)
            XCTAssertFalse(row.canClearRuling)
        }
    }

    func testARuledAwardCanBeRuledAgainOrCleared() async throws {
        try await withSettingsFixture { f in
            let a = try f.car(21)
            try f.car(12)
            try f.engine.setRuling(key: creativeWoodL1, entry: a)
            let row = try creativeRow(f)
            XCTAssertTrue(row.canRule)
            XCTAssertTrue(row.canClearRuling)
        }
    }

    func testCompleteBallotsBlockTheRaceJudgeEvenWhenARulingAlreadyDecidedTheAward() async throws {
        try await withSettingsFixture { f in
            let a = try f.car(21)
            let b = try f.car(12)
            let panel = try f.judges(3)
            try f.engine.setRuling(key: creativeWoodL1, entry: a)
            for judge in panel { try f.engine.castVote(judge: judge, key: creativeWoodL1, entry: b) }
            let row = try creativeRow(f)
            XCTAssertFalse(row.canRule)
            XCTAssertNotNil(row.ruleBlocker)
            XCTAssertTrue(row.canClearRuling)
        }
    }

    func testAnIgnoredRulingCanBeClearedWhileTheVotesDecideTheAward() async throws {
        try await withSettingsFixture { f in
            let a = try f.car(21)
            let b = try f.car(12)
            let panel = try f.judges(3)
            try f.engine.setRuling(key: creativeWoodL1, entry: a)
            try f.moveToOpen(a)
            for judge in panel { try f.engine.castVote(judge: judge, key: creativeWoodL1, entry: b) }
            let row = try creativeRow(f)
            XCTAssertFalse(row.canRule)
            XCTAssertTrue(row.canClearRuling)
        }
    }

    func testAnAwardWithoutJudgesSaysSoInsteadOfZeroMissing() async throws {
        try await withSettingsFixture { f in
            try f.car(1)
            XCTAssertEqual(try creativeRow(f).result, "Add judges to collect votes")
        }
    }

    func testUnnumberedCarsAreLabelledByRacer() async throws {
        try await withSettingsFixture { f in
            try f.car(nil)
            XCTAssertEqual(try creativeRow(f).eligible.map(\.label), ["Racer 0"])
        }
    }

    func testTheWarningAppearsBelowThreeJudgesAndNeverBlocks() async throws {
        try await withSettingsFixture { f in
            try f.car(1)
            XCTAssertEqual(
                JudgingBoard(f.engine.snapshot).judgeWarning,
                "Design awards need at least three judges. There are 0.")
            _ = try f.judges(2)
            XCTAssertEqual(
                JudgingBoard(f.engine.snapshot).judgeWarning,
                "Design awards need at least three judges. There are 2.")
            try f.engine.addJudge("Judge 3")
            XCTAssertNil(JudgingBoard(f.engine.snapshot).judgeWarning)
        }
    }

    func testAVoteForACarThatMovedLevelIsFlaggedAndShowsNoBallot() async throws {
        try await withSettingsFixture { f in
            let car = try f.car(21)
            try f.car(12)
            let panel = try f.judges(3)
            try f.engine.castVote(judge: panel[0], key: creativeWoodL1, entry: car)
            try f.moveToOpen(car)
            let board = JudgingBoard(f.engine.snapshot)
            let row = try XCTUnwrap(
                board.group(level: .only(LevelID(1)), body: .only(.wood))?.rows.first {
                    $0.key == creativeWoodL1
                })
            XCTAssertEqual(row.cells.first?.entry, nil)
            XCTAssertEqual(board.flags.count, 1)
            XCTAssertEqual(board.flags[0].kind, .vote(panel[0], creativeWoodL1))
            XCTAssertTrue(board.flags[0].message.contains("Judge 1"))
            XCTAssertTrue(board.flags[0].message.contains("Most Creative"))
            XCTAssertTrue(board.flags[0].message.contains("no longer in this group"))
        }
    }

    func testARulingForACarThatLeftTheGroupIsFlagged() async throws {
        try await withSettingsFixture { f in
            let car = try f.car(21)
            try f.car(12)
            try f.engine.setRuling(key: creativeWoodL1, entry: car)
            try f.moveToOpen(car)
            let board = JudgingBoard(f.engine.snapshot)
            XCTAssertEqual(board.flags.map(\.kind), [.ruling(creativeWoodL1)])
            XCTAssertTrue(board.flags[0].message.contains("Most Creative"))
        }
    }

    private func creativeRow(_ f: SettingsFixture) throws -> JudgingBoard.Row {
        let group = try XCTUnwrap(
            JudgingBoard(f.engine.snapshot).group(level: .only(LevelID(1)), body: .only(.wood)))
        return try XCTUnwrap(group.rows.first { $0.key == creativeWoodL1 })
    }
}
