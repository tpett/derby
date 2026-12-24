import DerbyCore
import DerbyEngine
import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class JudgingLayoutTests: XCTestCase {
    private let cardWidthAt1440: CGFloat = 1064

    private func group(judgeCount: Int) -> (JudgingBoard.Group, [JudgeSummary]) {
        let judges = (1...judgeCount).map { JudgeSummary(id: JudgeID(Int64($0)), name: "Judge \($0)") }
        let cars = (1...3).map {
            JudgingBoard.Car(
                id: EntryID(Int64($0)), number: $0, label: "#\($0) Maximilian Featherstonehaugh")
        }
        let tie = "Tie: " + cars.map(\.label).joined(separator: ", ")
        let key = AwardKey(award: .mostCreative, level: .only(LevelID(1)), bodyType: .only(.wood))
        let row = JudgingBoard.Row(
            key: key, title: "Most Trail Life-Like",
            cells: judges.map { JudgingBoard.Cell(judge: $0.id, entry: cars[0].id) },
            eligible: cars, rulingChoices: cars, result: tie, canRule: true, ruleBlocker: nil,
            canClearRuling: true, isDecided: false)
        return (JudgingBoard.Group(label: "Foxes, Wood Block", rows: [row]), judges)
    }

    func testThreeJudgesAndALongTieFitTheCardAtA1440Window() async throws {
        try await withSettingsFixture { f in
            let (group, judges) = group(judgeCount: 3)
            let view = JudgingGroupView(model: JudgingModel(engine: f.engine), group: group, judges: judges)
            let width = try await LayoutProbe.narrowestWidth(of: view)
            XCTAssertLessThanOrEqual(width, cardWidthAt1440)
        }
    }

    func testManyJudgesWrapInsteadOfWideningTheCard() async throws {
        try await withSettingsFixture { f in
            let (group, judges) = group(judgeCount: 9)
            let view = JudgingGroupView(model: JudgingModel(engine: f.engine), group: group, judges: judges)
            let width = try await LayoutProbe.narrowestWidth(of: view)
            XCTAssertLessThanOrEqual(width, cardWidthAt1440)
        }
    }
}
