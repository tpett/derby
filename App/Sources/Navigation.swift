import Observation
import SwiftUI

enum SidebarScreen: CaseIterable, Identifiable {
    case raceControl, roster, schedule, judging, timerDisplay, settings

    var id: Self { self }

    var title: String {
        switch self {
        case .raceControl: "Race Control"
        case .roster: "Roster & Check-in"
        case .schedule: "Heat Schedule"
        case .judging: "Design Judging"
        case .timerDisplay: "Timer & Display"
        case .settings: "Event Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .raceControl: "flag.checkered"
        case .roster: "person.3"
        case .schedule: "list.number"
        case .judging: "rosette"
        case .timerDisplay: "timer"
        case .settings: "gearshape"
        }
    }

    var shortcutDigit: Character {
        Character(String((Self.allCases.firstIndex(of: self) ?? 0) + 1))
    }

    var shortcutKey: KeyEquivalent { KeyEquivalent(shortcutDigit) }
}

@MainActor
@Observable
final class AppNavigation {
    private var current: SidebarScreen = .raceControl
    var settingsNotice: String?
    private(set) var timerLabRequested = false

    /// Asked before the sidebar leaves a screen; false means the screen will navigate itself later.
    @ObservationIgnored var departureGuard: ((SidebarScreen) -> Bool)?

    var selection: SidebarScreen {
        get { current }
        set {
            guard newValue != current else { return }
            guard departureGuard?(newValue) ?? true else { return }
            current = newValue
        }
    }

    func leave(to screen: SidebarScreen) {
        departureGuard = nil
        selection = screen
    }

    func requestTimerLab() {
        selection = .timerDisplay
        timerLabRequested = selection == .timerDisplay
    }

    func consumeTimerLabRequest() -> Bool {
        defer { timerLabRequested = false }
        return timerLabRequested
    }

    func openSettings(hasEvent: Bool) {
        guard hasEvent else {
            settingsNotice = "Event Settings belong to an event. Create or open an event first."
            return
        }
        selection = .settings
    }
}
