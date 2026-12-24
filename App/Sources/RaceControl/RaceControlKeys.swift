enum FocusField: Hashable {
    case current(lane: Int)
    case completed(heat: Int, lane: Int)
}

enum RaceControlKeys {
    static func returnAccepts(focus: FocusField?) -> Bool { focus == nil }
}
