enum PrintCommand: Equatable {
    case checkInSheet
    case ballots
    case unavailable(String)

    static func resolve(
        screen: SidebarScreen, hasEvent: Bool, ballotBlocker: String? = nil
    ) -> PrintCommand {
        guard hasEvent else {
            return .unavailable("Open or create an event to print its check-in sheet.")
        }
        guard screen == .judging else { return .checkInSheet }
        return ballotBlocker.map(PrintCommand.unavailable) ?? .ballots
    }

    static func menuTitle(for command: PrintCommand) -> String {
        switch command {
        case .checkInSheet: "Print Check-in Sheet…"
        case .ballots: "Print Ballots…"
        case .unavailable: "Print…"
        }
    }

    static func helpText(for command: PrintCommand) -> String? {
        if case .unavailable(let reason) = command { reason } else { nil }
    }
}
