import AppKit
import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class TextFieldHitAreaTests: XCTestCase {
    private func hosted() async -> (NSWindow, NSTextField, TextFieldHitArea.HitView) {
        let view = TextField("", text: .constant("hello world")).rosterField().frame(width: 300, height: 80)
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(x: 0, y: 0, width: 300, height: 80)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFront(nil)
        for _ in 0..<4 {
            host.layoutSubtreeIfNeeded()
            await Task.yield()
        }
        func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
            if let hit = view as? T { return hit }
            return view.subviews.lazy.compactMap { find(type, in: $0) }.first
        }
        return (window, find(NSTextField.self, in: host)!, find(TextFieldHitArea.HitView.self, in: host)!)
    }

    private func click(_ area: NSView, in window: NSWindow) {
        let event = NSEvent.mouseEvent(
            with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        area.mouseDown(with: event)
    }

    func testClickInThePaddingFocusesAnIdleField() async {
        let (window, field, area) = await hosted()
        XCTAssertNil(field.currentEditor())
        click(area, in: window)
        XCTAssertNotNil(field.currentEditor())
        window.orderOut(nil)
    }

    func testClickInThePaddingKeepsTheCaretOfAFieldBeingEdited() async {
        let (window, field, area) = await hosted()
        window.makeFirstResponder(field)
        let editor = field.currentEditor()!
        editor.selectedRange = NSRange(location: 3, length: 0)
        click(area, in: window)
        XCTAssertTrue(field.currentEditor() === editor)
        XCTAssertEqual(editor.selectedRange, NSRange(location: 3, length: 0))
        window.orderOut(nil)
    }
}
