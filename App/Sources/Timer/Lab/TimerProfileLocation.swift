import Foundation

enum TimerProfileLocation {
    /// Beside the event folders, so profiles are shared by every event on this Mac.
    static var directory: URL {
        let support =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        return EventFolder.defaultParent(applicationSupport: support)
            .appending(path: "TimerProfiles", directoryHint: .isDirectory)
    }
}
