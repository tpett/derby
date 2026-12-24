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
        window.makeKeyAndOrderFront(nil)
        await settle(host)
        return (host, window)
    }

    /// SwiftUI's accessibility nodes answer the AppKit accessibility selectors without declaring the protocol.
    private func attribute(_ node: NSObject, _ name: String) -> Any? { node.value(forKey: name) }

    private func children(_ node: NSObject) -> [NSObject] {
        (attribute(node, "accessibilityChildren") as? [Any] ?? []).compactMap { $0 as? NSObject }
    }

    private func elements(_ root: NSObject) -> [NSObject] {
        children(root).flatMap { [$0] + elements($0) }
    }

    private func button(_ root: NSObject, labelled label: String) -> NSObject? {
        elements(root).first {
            attribute($0, "accessibilityRole") as? String == NSAccessibility.Role.button.rawValue
                && attribute($0, "accessibilityLabel") as? String == label
        }
    }

    private func press(_ node: NSObject, in host: NSView) async {
        _ = node.perform(NSSelectorFromString("accessibilityPerformPress"))
        await settle(host)
    }

    private func isSelected(_ node: NSObject) -> Bool {
        attribute(node, "isAccessibilitySelected") as? Bool ?? false
    }

    func testAnUnnumberedNotHereRowCanBeOpenedForEditingWithoutCheckingTheCarIn() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details("Ann"), carNumber: nil)
            let model = RosterModel(engine: f.engine)
            let (host, window) = await hosted(model)
            defer { window.orderOut(nil) }
            let open = try XCTUnwrap(button(host, labelled: "Open Ann for editing"))
            await press(open, in: host)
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
            XCTAssertTrue(isSelected(selected))
            XCTAssertFalse(isSelected(other))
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
            await press(open, in: host)
            XCTAssertEqual(model.pendingChange, .edit(second, focus: nil))
            XCTAssertEqual(model.draft.weight, "4.50")
        }
    }

    func testTheRowButtonSpeaksTheWeightWithItsUnits() async throws {
        try await withSettingsFixture { f in
            let weighed = try f.engine.addEntry(details("Ann"), carNumber: 1)
            _ = try f.engine.addEntry(details("Bo"), carNumber: 2)
            _ = try f.engine.saveCheckIn(
                weighed,
                CheckInSave(
                    details: details("Ann"), carNumber: 1, weight: Weight(hundredths: 475),
                    inspection: .none, moveToOpen: false))
            let (host, window) = await hosted(RosterModel(engine: f.engine))
            defer { window.orderOut(nil) }
            let ann = try XCTUnwrap(button(host, labelled: "Open Ann for editing"))
            let bo = try XCTUnwrap(button(host, labelled: "Open Bo for editing"))
            XCTAssertTrue((attribute(ann, "accessibilityValue") as? String ?? "").contains("4.75 oz"))
            XCTAssertTrue((attribute(bo, "accessibilityValue") as? String ?? "").contains("Not weighed"))
        }
    }
}
