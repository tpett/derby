import AppKit

@testable import DerbyApp

/// Stands in for the Mac's own light or dark setting: the process-wide appearance every window without its own inherits.
@MainActor
enum SystemAppearance {
    /// Runs `body` with the process appearance set to `name`, as the system would leave it at launch, and restores the previous one afterwards.
    /// With `launched`, the app's production launch step runs first, so the pinned appearance gets its chance to win.
    static func with<R>(_ name: NSAppearance.Name, launched: Bool, _ body: () async throws -> R) async rethrows -> R {
        let previous = NSApp.appearance
        defer { NSApp.appearance = previous }
        NSApp.appearance = NSAppearance(named: name)
        if launched { AppAppearance.pin() }
        return try await body()
    }
}
