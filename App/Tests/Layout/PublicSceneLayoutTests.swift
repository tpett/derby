import DerbyCore
import DerbyEngine
import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class PublicSceneLayoutTests: XCTestCase {
    private let size = CGSize(width: 1920, height: 1080)

    private func raceEveryHeat(_ f: SettingsFixture, cars: Int) async throws {
        try f.engine.updateSettings { $0.laneCount = 4 }
        for number in 1...cars {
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
        for heat in f.heats {
            _ = try await f.engine.stageHeat(heat.id)
            let typed = heat.lanes.enumerated().compactMap { index, id in
                id.map {
                    TypedLaneResult(
                        lane: index + 1, time: "3.\(String(format: "%04d", Int($0.rawValue) * 100 + index))")
                }
            }
            try f.engine.accept(heat: heat.id, typed: typed)
        }
    }

    private func factory(_ f: SettingsFixture) -> PublicSceneFactory {
        PublicSceneFactory(snapshot: f.engine.snapshot, photos: SyntheticPhotos(entries: []), logo: nil)
    }

    private func elements<V: View>(_ scene: V) async -> (items: [AccessibilityTree.Element], window: CGRect) {
        await HostedWindow.with(
            scene.appDefaultFont().frame(width: size.width, height: size.height), size: size, lightAppearance: true
        ) { hosted in (AccessibilityTree.elements(in: hosted.host), hosted.window.frame) }
    }

    func testTenStandingsRowsAndThePageFooterAreAllOnScreenWithoutOverlap() async throws {
        try await withSettingsFixture { f in
            try await raceEveryHeat(f, cars: 12)
            let (items, window) = await elements(factory(f).standings(group: .allLevels, page: 0))
            let rows = items.filter { $0.text.hasPrefix("Place ") }
            XCTAssertEqual(rows.count, 10)
            let footer = try XCTUnwrap(items.first { $0.text == "Page 1 of 2" }, "page footer")
            XCTAssertTrue(footer.frame.isInside(window), "footer \(footer.frame) is outside \(window)")
            for row in rows {
                XCTAssertTrue(row.frame.isInside(window), "\(row.text) is outside the screen")
                XCTAssertFalse(row.frame.overlaps(footer.frame), "the footer covers \(row.text)")
            }
            for (upper, lower) in zip(rows, rows.dropFirst()) {
                XCTAssertFalse(upper.frame.overlaps(lower.frame), "\(upper.text) overlaps \(lower.text)")
            }
            let panels = items.filter { $0.role == "AXStaticText" && $0.label.contains(",") && $0.frame.height > 150 }
            for panel in panels {
                XCTAssertTrue(panel.frame.isInside(window), "panel \(panel.label) is outside the screen")
                XCTAssertFalse(rows.contains { $0.frame.overlaps(panel.frame) }, "panel \(panel.label) covers a row")
            }
        }
    }

    func testNowRacingShowsEveryLaneInsideTheScreenAboveTheBottomStripWithoutOverlap() async throws {
        try await withSettingsFixture { f in
            try await raceEveryHeat(f, cars: 12)
            let extra = try f.engine.addOneOffHeat(lanes: (1...4).map { f.entryID(number: $0) })
            _ = try await f.engine.stageHeat(extra)
            let snapshot = f.engine.snapshot
            let heat = try XCTUnwrap(PublicSnapshotData(snapshot).nowRacingHeat)
            let (items, window) = await elements(factory(f).nowRacing(heat: heat))
            let lanes = (1...4).compactMap { lane in items.first { $0.text.hasPrefix("Lane \(lane),") } }
            XCTAssertEqual(lanes.count, 4)
            let strip = try XCTUnwrap(items.first { $0.text == "LAST HEAT" }, "bottom strip")
            for lane in lanes {
                XCTAssertTrue(lane.frame.isInside(window), "\(lane.text) is outside the screen")
                XCTAssertFalse(lane.frame.overlaps(strip.frame), "the bottom strip covers \(lane.text)")
                XCTAssertTrue(lane.text.contains("Featherstonehaugh"), "the long name is shown in full: \(lane.text)")
            }
            for (upper, lower) in zip(lanes, lanes.dropFirst()) {
                XCTAssertFalse(upper.frame.overlaps(lower.frame), "\(upper.text) overlaps \(lower.text)")
            }
        }
    }
}
