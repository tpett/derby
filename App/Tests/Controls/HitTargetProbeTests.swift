import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class HitTargetProbeTests: XCTestCase {
    private let size = CGSize(width: 300, height: 200)

    private func controls(_ view: some View) async -> [NativeControl] {
        await SnapshotRenderer.nativeControls(in: view.frame(width: size.width, height: size.height), size: size)
    }

    func testGuardMeasuresAPlainSwiftUIButtonWhoseFrameIsOutsideTheLabel() async {
        let found = await controls(Button("Short") {}.buttonStyle(.plain).frame(minHeight: 44))
        XCTAssertEqual(found.map(\.label), ["Short"])
        XCTAssertLessThan(found.first?.frame.height ?? 100, 44)
    }

    func testGuardMeasuresASwiftUIButtonWhoseStyleFramesTheLabel() async {
        let found = await controls(Button("Tall") {}.buttonStyle(RosterButtonStyle()))
        XCTAssertEqual(found.map(\.label), ["Tall"])
        XCTAssertGreaterThanOrEqual(found.first?.frame.height ?? 0, 44)
    }

    func testGuardCountsEachControlOnce() async {
        let found = await controls(
            VStack {
                Button("Plain") {}.buttonStyle(.plain)
                TextField("t", text: .constant(""))
            })
        XCTAssertEqual(found.count, 2)
    }
}
