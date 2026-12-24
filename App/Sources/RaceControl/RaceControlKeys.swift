import SwiftUI

enum FocusField: Hashable {
    case current(lane: Int)
    case completed(heat: Int, lane: Int)
}

enum RaceControlKeys {
    enum ReturnTarget: Equatable {
        case field
        case display
        case accept
    }

    /// A focused time field keeps Return, then a reveal or pager scene takes it, then Accept Result.
    static func returnTarget(focus: FocusField?, displayTakesKeys: Bool) -> ReturnTarget {
        if focus != nil { return .field }
        return displayTakesKeys ? .display : .accept
    }

    static func returnAccepts(focus: FocusField?, displayTakesKeys: Bool = false) -> Bool {
        returnTarget(focus: focus, displayTakesKeys: displayTakesKeys) == .accept
    }

    /// Space and the arrows type into a time field, so they only drive the projector when none has focus.
    static func routesToDisplay(focus: FocusField?) -> Bool { focus == nil }

    static func displayKey(for key: KeyEquivalent) -> DesignAwardsPager.Key? {
        switch key {
        case .space, .return: .space
        case .leftArrow: .leftArrow
        case .rightArrow: .rightArrow
        case .upArrow: .upArrow
        case .downArrow: .downArrow
        default: nil
        }
    }
}
