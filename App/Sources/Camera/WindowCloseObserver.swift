import AppKit
@preconcurrency import ObjectiveC
import SwiftUI

/// Calls `onClose` when the sheet's window, or the window it hangs from, closes.
struct WindowCloseObserver: NSViewRepresentable {
    let onClose: @MainActor () -> Void

    func makeNSView(context: Context) -> NSView { Anchor(onClose: onClose) }
    func updateNSView(_ view: NSView, context: Context) {}

    final class Anchor: NSView {
        private let onClose: @MainActor () -> Void
        private var observer: NSObjectProtocol?

        init(onClose: @escaping @MainActor () -> Void) {
            self.onClose = onClose
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        deinit {
            observer.map(NotificationCenter.default.removeObserver)
        }

        override func viewDidMoveToWindow() {
            observer.map(NotificationCenter.default.removeObserver)
            observer = nil
            guard let window else { return }
            let owners = [window, window.sheetParent].compactMap { $0 }
            observer = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: nil, queue: .main
            ) { [onClose] note in
                guard let closing = note.object as? NSWindow, owners.contains(closing) else { return }
                MainActor.assumeIsolated { onClose() }
            }
        }
    }
}
