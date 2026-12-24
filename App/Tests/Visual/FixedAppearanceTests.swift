import AppKit
import SwiftUI
import XCTest

@testable import DerbyApp

/// The interface is one light palette whatever the Mac's appearance (docs/branding.md): the process appearance is pinned at launch.
@MainActor
final class FixedAppearanceTests: XCTestCase {
    private let contrastFloor = 4.5
    private let newEventSize = CGSize(width: 520, height: 300)

    func testLaunchPinsTheProcessToTheLightAppearance() {
        XCTAssertEqual(NSApp.appearance?.name, .aqua)
    }

    func testPinningOverridesADarkSystemAppearance() async {
        await SystemAppearance.with(.darkAqua, launched: false) {
            XCTAssertEqual(NSApp.effectiveAppearance.name, .darkAqua)
        }
        await SystemAppearance.with(.darkAqua, launched: true) {
            XCTAssertEqual(NSApp.effectiveAppearance.name, .aqua)
        }
    }

    func testTheHarnessCanShowADarkSystemSheetWhenNothingIsPinned() async throws {
        try await SystemAppearance.with(.darkAqua, launched: false) {
            try await withNewEvent { image, _ in
                XCTAssertLessThan(PixelSampling(image: image).color(x: 4, y: 4).luminance, 0.1)
            }
        }
    }

    func testNewEventIsALightPanelWithReadableButtonsInBothSystemAppearances() async throws {
        for system in [NSAppearance.Name.aqua, .darkAqua] {
            try await SystemAppearance.with(system, launched: true) {
                try await withNewEvent { image, labelRects in
                    let pixels = PixelSampling(image: image)
                    XCTAssertGreaterThan(pixels.color(x: 4, y: 4).luminance, 0.7, "panel under \(system.rawValue)")
                    XCTAssertEqual(Set(labelRects.keys), ["Cancel", "Choose…", "Create"], system.rawValue)
                    for (label, rect) in labelRects {
                        XCTAssertGreaterThanOrEqual(
                            pixels.labelContrast(in: rect.insetBy(dx: 6, dy: 6)), self.contrastFloor,
                            "\(label) under \(system.rawValue)")
                    }
                }
            }
        }
    }

    func testEverySheetAndScreenIsALightSurfaceUnderADarkSystemAppearance() async throws {
        let names = [
            "admin-welcome", "admin-roster", "admin-event-settings", "admin-timer", "admin-race-control",
            "admin-schedule", "admin-judging", "window-help", "sheet-restore-backup", "sheet-audit-log",
            "sheet-camera-denied", "sheet-timer-lab",
        ]
        try await SystemAppearance.with(.darkAqua, launched: true) {
            try await VisualQAScenario.with { scenario in
                for shot in try scenario.shots(named: names) {
                    let image = try await SnapshotRenderer.render(shot.view, size: shot.size)
                    let whole = CGRect(origin: .zero, size: shot.size)
                    XCTAssertGreaterThan(PixelSampling(image: image).background(in: whole).luminance, 0.6, shot.name)
                }
            }
        }
    }

    private func withNewEvent(
        _ body: (NSBitmapImageRep, [String: CGRect]) throws -> Void
    ) async throws {
        try await VisualQAScenario.with(needs: .welcome) { scenario in
            let size = newEventSize
            try await HostedWindow.with(
                CreateEventView(session: scenario.empty).appDefaultFont().frame(width: size.width, height: size.height),
                size: size
            ) { hosted in
                let field = try XCTUnwrap(hosted.textField(labelled: "Event name"))
                hosted.window.makeFirstResponder(field)
                field.currentEditor()?.insertText("Spring Derby")
                await hosted.settle()
                let image = try SnapshotRenderer.bitmap(of: hosted.host, size: size)
                var rects: [String: CGRect] = [:]
                for element in AccessibilityTree.elements(in: hosted.host)
                where element.role == NSAccessibility.Role.button.rawValue {
                    rects[element.label] = Self.bitmapRect(of: element.frame, in: hosted)
                }
                try body(image, rects)
            }
        }
    }

    private static func bitmapRect(of screenFrame: CGRect, in hosted: HostedWindow) -> CGRect {
        let local = hosted.host.convert(hosted.window.convertFromScreen(screenFrame), from: nil)
        let top = hosted.host.isFlipped ? local.minY : hosted.host.bounds.height - local.maxY
        return CGRect(x: local.minX, y: top, width: local.width, height: local.height)
    }
}
