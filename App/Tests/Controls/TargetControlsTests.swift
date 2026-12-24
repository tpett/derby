import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class TargetControlsTests: XCTestCase {
    private let minimum = TargetControl.minHeight

    func testMenuIsAtLeastAsTallAsTheHitTarget() {
        let view = TargetMenu("Check-in sheet") { Button("Print") {} }
        XCTAssertGreaterThanOrEqual(LayoutProbe.fittingHeight(of: view, width: 300), minimum)
    }

    func testPickerIsAtLeastAsTallAsTheHitTarget() {
        let view = TargetPicker(
            title: "Lanes", selection: .constant(2), options: (2...4).map { TargetOption($0, "\($0) lanes") })
        XCTAssertGreaterThanOrEqual(LayoutProbe.fittingHeight(of: view, width: 300), minimum)
    }

    func testCheckboxAndChipToggleAreAtLeastAsTallAsTheHitTarget() {
        for appearance in [TargetToggle.Appearance.checkbox, .chip] {
            let view = TargetToggle("Reverse", isOn: .constant(true), appearance: appearance)
            XCTAssertGreaterThanOrEqual(LayoutProbe.fittingHeight(of: view, width: 300), minimum)
        }
    }

    func testLinkButtonIsAtLeastAsTallAsTheHitTarget() {
        let view = Button("Re-run car") {}.buttonStyle(TargetLinkButtonStyle())
        XCTAssertGreaterThanOrEqual(LayoutProbe.fittingHeight(of: view, width: 300), minimum)
    }

    func testRosterFieldReservesTheWholeFieldHeightForClicks() async throws {
        let view = TextField("Name", text: .constant("")).rosterField().frame(width: 300, height: 80)
        let fields = await SnapshotRenderer.nativeControls(in: view, size: CGSize(width: 300, height: 80))
        XCTAssertEqual(fields.count, 1)
        XCTAssertGreaterThanOrEqual(fields[0].frame.height, minimum)
    }

    func testPickerShowsTheSelectedOptionTitle() async throws {
        let view = TargetPicker(
            title: "Lanes", selection: .constant(3), options: (2...4).map { TargetOption($0, "\($0) lanes") })
        let size = CGSize(width: 240, height: 80)
        let text = try await SnapshotRenderer.visibleText(of: view.frame(width: size.width), size: size)
        XCTAssertTrue(text.contains { $0.contains("3 lanes") }, "\(text)")
    }
}
