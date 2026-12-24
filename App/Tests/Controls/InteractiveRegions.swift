import AppKit
import SwiftUI

@testable import DerbyApp

/// The interactive regions a user can click, read from the accessibility tree of the rendered view.
@MainActor
enum InteractiveRegions {
    struct Region: CustomStringConvertible {
        var label: String
        var frame: CGRect
        var description: String { "\(label) \(Int(frame.width))x\(Int(frame.height))" }
    }

    /// The selectable rows of every native list in the view, at the size AppKit lays them out.
    static func tableRows<V: View>(_ view: V, size: CGSize) async -> [Region] {
        await HostedWindow.with(view.frame(width: size.width, height: size.height), size: size) { hosted in
            var rows: [Region] = []
            func visit(_ view: NSView) {
                if let table = view as? NSTableView {
                    for row in 0..<table.numberOfRows {
                        rows.append(Region(label: "row \(row)", frame: table.rect(ofRow: row)))
                    }
                }
                view.subviews.forEach(visit)
            }
            visit(hosted.host)
            return rows
        }
    }

    static func measure<V: View>(_ view: V, size: CGSize, roles: Set<NSAccessibility.Role>) async -> [Region] {
        await HostedWindow.with(view.frame(width: size.width, height: size.height), size: size) { hosted in
            AccessibilityTree.elements(in: hosted.host)
                .filter { roles.contains(NSAccessibility.Role(rawValue: $0.role)) }
                .map { Region(label: $0.primaryText, frame: $0.frame) }
        }
    }
}
