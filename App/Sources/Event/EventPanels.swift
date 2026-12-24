import AppKit

struct EventPanelConfiguration: Equatable {
    var canChooseFiles: Bool
    var canChooseDirectories: Bool
    var canCreateDirectories: Bool
    var treatsFilePackagesAsDirectories: Bool

    /// A `.derby` event is a file package, so the panel must allow choosing files.
    static let openEvent = EventPanelConfiguration(
        canChooseFiles: true, canChooseDirectories: true, canCreateDirectories: false,
        treatsFilePackagesAsDirectories: false)

    static let eventLocation = EventPanelConfiguration(
        canChooseFiles: false, canChooseDirectories: true, canCreateDirectories: true,
        treatsFilePackagesAsDirectories: false)

    @MainActor
    func apply(to panel: NSOpenPanel) {
        panel.canChooseFiles = canChooseFiles
        panel.canChooseDirectories = canChooseDirectories
        panel.canCreateDirectories = canCreateDirectories
        panel.treatsFilePackagesAsDirectories = treatsFilePackagesAsDirectories
    }
}

@MainActor
enum EventPanels {
    static func chooseEventFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Open Event"
        panel.message = "Choose a Derby event."
        panel.prompt = "Open"
        EventPanelConfiguration.openEvent.apply(to: panel)
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func chooseParentFolder(startingAt start: URL) -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Choose Event Location"
        panel.prompt = "Choose"
        panel.directoryURL = start
        EventPanelConfiguration.eventLocation.apply(to: panel)
        return panel.runModal() == .OK ? panel.url : nil
    }
}

extension EventSession {
    static let live = EventSession(recents: RecentEvents(storage: UserDefaultsRecentEventsStorage()))

    func chooseAndOpenEvent() {
        if let folder = EventPanels.chooseEventFolder() { requestOpen(folder) }
    }

    func makeCreateForm() -> CreateEventForm {
        let support =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        return CreateEventForm(
            parent: EventFolder.defaultParent(applicationSupport: support),
            home: FileManager.default.homeDirectoryForCurrentUser)
    }
}
