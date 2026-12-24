enum PrintCommand: Equatable {
    case checkInSheet
    case unavailable(String)

    static func resolve(screen: SidebarScreen, hasEvent: Bool) -> PrintCommand {
        hasEvent
            ? .checkInSheet
            : .unavailable("Open or create an event to print its check-in sheet.")
    }

    static func menuTitle(for command: PrintCommand) -> String {
        switch command {
        case .checkInSheet: "Print Check-in Sheet…"
        case .unavailable(let reason): "Print… (\(reason))"
        }
    }
}
