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

    func testGuardReportsAnUndersizedDisclosure() async {
        let found = await controls(DisclosureGroup("Details") { Text("More") })
        let disclosure = found.filter { $0.kind == "AXDisclosureTriangle" }
        XCTAssertEqual(disclosure.count, 1, "\(found)")
        XCTAssertLessThan(disclosure.first?.frame.height ?? 100, 44)
    }

    func testGuardReportsAnUndersizedTextEditor() async {
        let found = await controls(TextEditor(text: .constant("bytes")).frame(height: 30))
        let editors = found.filter { $0.kind == "AXTextArea" }
        XCTAssertEqual(editors.count, 1, "\(found)")
        XCTAssertLessThan(editors.first?.frame.height ?? 100, 44)
    }

    func testGuardDoesNotCountAnNSControlAgainThroughItsAccessibilityElement() async {
        let found = await controls(
            VStack {
                TextField("t", text: .constant("")).rosterField()
                Picker("p", selection: .constant(1)) { Text("one").tag(1) }
            })
        XCTAssertEqual(found.count, 2, "\(found)")
    }

    func testGuardIgnoresThePartsOfASystemScrollBar() async {
        let rows = VStack(spacing: 0) { ForEach(0..<60) { Text("Row \($0)").frame(height: 44) } }
        let found = await controls(ScrollView { rows }.scrollIndicators(.visible))
        XCTAssertEqual(found.filter { $0.kind == "AXButton" }.map(\.description), [])
    }

    func testGuardMeasuresButtonsInsideAListRow() async {
        let list = List(0..<3) { index in Button("Row \(index)") {}.buttonStyle(.plain) }
        let found = await controls(list).filter { $0.kind == "AXButton" }
        XCTAssertEqual(found.count, 3, "\(found)")
        XCTAssertTrue(found.allSatisfy { $0.frame.height < 44 }, "\(found)")
    }
}
