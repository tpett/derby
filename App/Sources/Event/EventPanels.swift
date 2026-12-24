import AppKit

@MainActor
enum EventPanels {
    static func chooseEventFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Open Event"
        panel.message = "Choose a Derby event folder."
        panel.prompt = "Open"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func chooseParentFolder(startingAt start: URL) -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Choose Event Location"
        panel.prompt = "Choose"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = start
        return panel.runModal() == .OK ? panel.url : nil
    }
}

extension EventSession {
    static let live = EventSession(recents: RecentEvents(storage: UserDefaultsRecentEventsStorage()))

    func chooseAndOpenEvent() {
        if let folder = EventPanels.chooseEventFolder() { attemptOpen(folder) }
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
