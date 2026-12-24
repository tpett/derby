import AppKit
import SwiftUI

@MainActor
enum LayoutProbe {
    private final class Box { var width: CGFloat = 0 }

    /// The narrowest width the view lays itself out at, found by offering it far too little.
    static func narrowestWidth<V: View>(of view: V) async throws -> CGFloat {
        let width: CGFloat = 100
        let box = Box()
        let probed =
            view
            .background(
                GeometryReader { geometry in
                    Color.clear.onAppear { box.width = geometry.size.width }
                }
            )
            .frame(width: width, alignment: .leading)
        _ = try await SnapshotRenderer.render(probed, size: CGSize(width: width, height: 1200))
        return box.width
    }

    /// The height the view asks for at the given width, as laid out by AppKit.
    static func fittingHeight<V: View>(of view: V, width: CGFloat) -> CGFloat {
        let host = NSHostingView(rootView: view.frame(width: width))
        return host.fittingSize.height
    }

    static func fittingWidth<V: View>(of view: V) -> CGFloat {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(
            contentRect: CGRect(x: -20_000, y: -20_000, width: 800, height: 200), styleMask: [.borderless],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.orderOut(nil) }
        return host.fittingSize.width
    }
}
