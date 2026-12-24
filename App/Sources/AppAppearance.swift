import AppKit

/// The interface is one light palette whatever the Mac's appearance (docs/branding.md).
enum AppAppearance {
    static var light: NSAppearance { NSAppearance(named: .aqua)! }

    /// Windows, sheets, alerts, menus and file panels all inherit the application's appearance.
    @MainActor
    static func pin() {
        NSApplication.shared.appearance = light
    }
}
