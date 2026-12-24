import SwiftUI

enum FocusField: Hashable {
    case current(lane: Int)
    case completed(heat: Int, lane: Int)
}

enum RaceControlKeys {
    static func returnAccepts(focus: FocusField?) -> Bool { focus == nil }

    /// Space and the arrows type into a time field, so they only drive the projector when none has focus.
    static func routesToDisplay(focus: FocusField?) -> Bool { focus == nil }

    static func displayKey(for key: KeyEquivalent) -> DesignAwardsPager.Key? {
        switch key {
        case .space: .space
        case .leftArrow: .leftArrow
        case .rightArrow: .rightArrow
        case .upArrow: .upArrow
        case .downArrow: .downArrow
        default: nil
        }
    }
}
