import AppKit
import DerbyCore
import DerbyEngine
import DerbyTimer
import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class RaceControlScreenHostTests: XCTestCase {
    private let size = CGSize(width: 1440, height: 1600)

    private struct Race {
        let f: SettingsFixture
        let stub: StubTimer
        let heat: Int
    }

    private func armedRace(_ f: SettingsFixture) async throws -> Race {
        try f.engine.updateSettings { $0.laneCount = 4 }
        try f.readyCars(4)
        try f.engine.buildSchedule(seed: 1)
        let stub = try await f.attachTimer()
        let heat = f.heats[0].id
        _ = try await f.engine.stageHeat(heat)
        try await f.engine.arm(heat: heat)
        return Race(f: f, stub: stub, heat: heat)
    }

    private func finishRace(_ race: Race) async {
        let lanes = (1...4).map { DerbyTimer.LaneResult(lane: $0, time: 3_040_000 + $0 * 9_700, place: nil) }
        await race.stub.emit(.gateOpened)
        await race.stub.emit(.result(lanes))
    }

    private func isAccepted(_ race: Race) -> Bool {
        race.f.engine.snapshot.runs.contains { $0.heatID == race.heat && $0.isAccepted }
    }

    private func screen(_ engine: RaceEngine, display: PublicDisplayController? = nil) -> some View {
        RaceControlScreen(engine: engine, display: display)
    }

    func testReturnAcceptsTheTimerResultWhenNoTimeFieldHasFocus() async throws {
        try await withSettingsFixture { f in
            let race = try await armedRace(f)
            await HostedWindow.with(screen(f.engine), size: size, styleMask: [.titled], isKey: true) { hosted in
                await finishRace(race)
                await hosted.settle()
                hosted.pressReturn()
                await waitUntil("Return to accept the result") { isAccepted(race) }
            }
            XCTAssertTrue(isAccepted(race))
        }
    }

    func testReturnInAFocusedTimeFieldSubmitsTheFieldAndOnlyTheNextReturnAccepts() async throws {
        try await withSettingsFixture { f in
            let race = try await armedRace(f)
            await HostedWindow.with(screen(f.engine), size: size, styleMask: [.titled], isKey: true) { hosted in
                await finishRace(race)
                await hosted.settle()
                let fields = hosted.textFields()
                XCTAssertEqual(fields.count, 4, "one time field per lane")
                let field = fields.first
                hosted.window.makeFirstResponder(field)
                await hosted.settle()
                XCTAssertNotNil(field?.currentEditor(), "the time field should be editing")

                hosted.pressReturn()
                await hosted.settle()
                XCTAssertFalse(isAccepted(race), "Return in a focused time field must not accept the result")
                XCTAssertNil(field?.currentEditor(), "Return should submit the field and release focus")

                hosted.pressReturn()
                await waitUntil("the next Return to accept the result") { isAccepted(race) }
            }
        }
    }

    func testATimerResultReplacesTimesTypedForThatHeatAndSaysSo() async throws {
        try await withSettingsFixture { f in
            let race = try await armedRace(f)
            await HostedWindow.with(screen(f.engine), size: size, styleMask: [.titled], isKey: true) { hosted in
                let field = hosted.textFields().first
                hosted.window.makeFirstResponder(field)
                (field?.currentEditor() as? NSTextView)?.insertText(
                    "9.9", replacementRange: NSRange(location: NSNotFound, length: 0))
                XCTAssertEqual(field?.stringValue, "9.9")

                await finishRace(race)
                await waitPolling("the timer's result to replace the typed time") {
                    hosted.pass()
                    return hosted.textFields().first?.stringValue.hasPrefix("3.04") == true
                }
                let notice = "The timer's result replaced the times you typed."
                await waitPolling("the replacement notice to show") {
                    hosted.pass()
                    return AccessibilityTree.elements(in: hosted.host).contains { $0.text.contains(notice) }
                }
                XCTAssertFalse(isAccepted(race))
            }
        }
    }

    func testReturnRevealsTheNextPodiumPlaceInsteadOfAcceptingWhileThePodiumIsOnTheProjector() async throws {
        try await withSettingsFixture { f in
            try f.engine.updateSettings { $0.laneCount = 4 }
            try f.readyCars(4)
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
            let extra = try f.engine.addOneOffHeat(lanes: (1...4).map { f.entryID(number: $0) })
            let stub = try await f.attachTimer()
            _ = try await f.engine.stageHeat(extra)
            try await f.engine.arm(heat: extra)
            let race = Race(f: f, stub: stub, heat: extra)

            let display = PublicDisplayController(engine: f.engine)
            defer { display.stop() }
            let level = try XCTUnwrap(f.engine.snapshot.levels.first?.id)
            if case .needsConfirmation = display.pick(.podium(.level(level))) { display.confirmPendingPick() }
            XCTAssertTrue(display.takesKeys)
            let before = try XCTUnwrap(display.reveal?.remaining)
            XCTAssertGreaterThan(before, 0)

            await HostedWindow.with(
                screen(f.engine, display: display), size: size, styleMask: [.titled], isKey: true
            ) { hosted in
                await finishRace(race)
                await hosted.settle()
                hosted.pressReturn()
                await waitUntil("Return to reveal a podium place") { display.reveal?.remaining == before - 1 }
                XCTAssertFalse(isAccepted(race), "Return belongs to the podium reveal, not Accept Result")
            }
        }
    }
}
