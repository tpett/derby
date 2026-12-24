import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

@MainActor
final class RaceControlLayoutTests: XCTestCase {
    private let size = CGSize(width: 1440, height: 2200)

    private func stagedHeatWithLongNames(_ f: SettingsFixture) async throws {
        try f.engine.updateSettings { $0.laneCount = 4 }
        for number in 1...4 {
            let id = try f.engine.saveCheckIn(
                nil,
                CheckInSave(
                    details: EntryDetails(
                        racerName: "Bartholomew Montgomery-Featherstonehaugh the \(number)th",
                        carName: "Car \(number)", levelID: LevelID(1), class: .official, bodyType: .wood),
                    carNumber: number, weight: Weight(hundredths: 450), inspection: .passed))
            try f.engine.setCheckedIn(id, true)
        }
        try f.engine.buildSchedule(seed: 1)
        _ = try await f.engine.stageHeat(f.heats[0].id)
    }

    private func elements(_ f: SettingsFixture) async -> (items: [AccessibilityTree.Element], window: CGRect) {
        await HostedWindow.with(RaceControlScreen(engine: f.engine), size: size, styleMask: [.titled]) { hosted in
            (AccessibilityTree.elements(in: hosted.host), hosted.window.frame)
        }
    }

    func testEachLaneHasARowAndALongRacerNameNeverReachesItsTimeField() async throws {
        try await withSettingsFixture { f in
            try await stagedHeatWithLongNames(f)
            let (items, window) = await elements(f)
            for lane in 1...4 {
                let label = items.first { $0.text == "Lane \(lane)" }
                let name = items.first { $0.text.hasPrefix("#\(lane),") }
                let time = items.first { $0.label == "Lane \(lane) time in seconds" }
                XCTAssertNotNil(label, "lane \(lane) label")
                let nameFrame = try XCTUnwrap(name, "lane \(lane) racer").frame
                let timeFrame = try XCTUnwrap(time, "lane \(lane) time field").frame
                XCTAssertFalse(nameFrame.overlaps(timeFrame), "lane \(lane): \(nameFrame) covers \(timeFrame)")
                XCTAssertTrue(timeFrame.isInside(window), "lane \(lane) time field is clipped")
            }
        }
    }

    func testTheEssentialRaceActionsAreInsideTheWindowAt1440() async throws {
        try await withSettingsFixture { f in
            try await stagedHeatWithLongNames(f)
            let (items, window) = await elements(f)
            for title in ["Accept result", "Arm gate", "Enter by hand", "Unstage", "Re-run heat"] {
                let button = try XCTUnwrap(items.first { $0.role == "AXButton" && $0.label == title }, title)
                XCTAssertTrue(button.frame.isInside(window), "\(title) at \(button.frame) is outside \(window)")
            }
        }
    }
}
