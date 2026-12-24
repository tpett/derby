import AppKit
import DerbyCore
import DerbyEngine
import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class RosterRowAccessibilityTests: XCTestCase {
    private func details(_ racer: String) -> EntryDetails {
        EntryDetails(
            racerName: racer, carName: "Rocket", levelID: LevelID(1), class: .official,
            bodyType: .wood)
    }

    private func settle(_ host: NSView) async {
        for _ in 0..<8 {
            host.layoutSubtreeIfNeeded()
            await Task.yield()
            turnRunLoop()
        }
    }

    private func turnRunLoop() {
        RunLoop.current.run(mode: .default, before: Date())
    }

    private func hosted(_ model: RosterModel) async -> (NSHostingView<some View>, NSWindow) {
        let size = CGSize(width: 1100, height: 700)
        let host = NSHostingView(rootView: RosterListView(model: model).frame(width: size.width, height: size.height))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: size),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        await settle(host)
        return (host, window)
    }

    private func elements(_ root: Any) -> [any NSAccessibilityProtocol] {
        var found: [any NSAccessibilityProtocol] = []
        func visit(_ node: Any) {
            let children = (node as? any NSAccessibilityProtocol)?.accessibilityChildren() ?? []
            for child in children {
                if let child = child as? any NSAccessibilityProtocol { found.append(child) }
                visit(child)
            }
        }
        visit(root)
        return found
    }

    private func button(_ root: Any, labelled label: String) -> (any NSAccessibilityProtocol)? {
        elements(root).first { $0.accessibilityRole() == .button && $0.accessibilityLabel() == label }
    }

    func testAnUnnumberedNotHereRowCanBeOpenedForEditingWithoutCheckingTheCarIn() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details("Ann"), carNumber: nil)
            let model = RosterModel(engine: f.engine)
            let (host, window) = await hosted(model)
            defer { window.orderOut(nil) }
            let open = try XCTUnwrap(button(host, labelled: "Open Ann for editing"))
            XCTAssertTrue(open.accessibilityPerformPress())
            XCTAssertEqual(model.draft.entryID, id)
            XCTAssertEqual(model.draft.racerName, "Ann")
            XCTAssertFalse(f.engine.snapshot.roster[0].checkedIn)
        }
    }

    func testTheLoadedRowReportsItselfSelected() async throws {
        try await withSettingsFixture { f in
            let first = try f.engine.addEntry(details("Ann"), carNumber: 1)
            _ = try f.engine.addEntry(details("Bo"), carNumber: 2)
            let model = RosterModel(engine: f.engine)
            model.edit(first)
            let (host, window) = await hosted(model)
            defer { window.orderOut(nil) }
            let selected = try XCTUnwrap(button(host, labelled: "Open Ann for editing"))
            let other = try XCTUnwrap(button(host, labelled: "Open Bo for editing"))
            XCTAssertEqual(selected.accessibilityValue() as? Int, 1)
            XCTAssertNotEqual(other.accessibilityValue() as? Int, 1)
        }
    }

    func testOpeningARowOverUnsavedEditsAsksInsteadOfReplacingTheForm() async throws {
        try await withSettingsFixture { f in
            let first = try f.engine.addEntry(details("Ann"), carNumber: 1)
            let second = try f.engine.addEntry(details("Bo"), carNumber: 2)
            let model = RosterModel(engine: f.engine)
            model.edit(first)
            model.draft.weight = "4.50"
            let (host, window) = await hosted(model)
            defer { window.orderOut(nil) }
            let open = try XCTUnwrap(button(host, labelled: "Open Bo for editing"))
            XCTAssertTrue(open.accessibilityPerformPress())
            XCTAssertEqual(model.pendingChange, .edit(second, focus: nil))
            XCTAssertEqual(model.draft.weight, "4.50")
        }
    }
}
