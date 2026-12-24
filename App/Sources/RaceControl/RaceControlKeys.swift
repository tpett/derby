import SwiftUI

enum RaceControlKeys {
    /// Return belongs to a focused time field; only an unfocused screen accepts the heat with it.
    static func returnAccepts(fieldFocused: Bool) -> Bool { !fieldFocused }

    /// Command-N stages the next heat on Race Control, so New Event moves aside there.
    static func newEventModifiers(selection: SidebarScreen, hasEvent: Bool) -> EventModifiers {
        selection == .raceControl && hasEvent ? [.command, .option] : [.command]
    }
}
