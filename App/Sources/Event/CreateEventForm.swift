import DerbyEngine
import Foundation

struct CreateEventForm: Equatable {
    var title: String
    var parent: URL {
        didSet { if parent != oldValue { acknowledgedWarning = false } }
    }
    let home: URL
    var acknowledgedWarning = false

    init(title: String = "", parent: URL, home: URL) {
        self.title = title
        self.parent = parent
        self.home = home
    }

    var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var folderURL: URL? { EventFolder.url(in: parent, title: trimmedTitle) }

    var warning: EventLocationWarning? { EventLocationWarning.check(folder: parent, home: home) }

    var canCreate: Bool { disabledReason == nil }

    var disabledReason: String? {
        if trimmedTitle.isEmpty { return "Enter an event name." }
        if trimmedTitle.count > RaceEngine.maxTitleLength {
            return "Event names are limited to \(RaceEngine.maxTitleLength) characters."
        }
        if folderURL == nil { return "The event name needs at least one usable character." }
        if warning != nil, !acknowledgedWarning {
            return "Confirm that you want to use this synced location, or choose another folder."
        }
        return nil
    }
}
