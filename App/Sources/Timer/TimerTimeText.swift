enum TimerTimeText {
    /// Milliseconds, rounded half up in integer arithmetic.
    static func seconds(microseconds: Int) -> String {
        guard microseconds >= 0 else { return "—" }
        let milliseconds = microseconds / 1000 + (microseconds % 1000 >= 500 ? 1 : 0)
        let fraction = String(milliseconds % 1000)
        return "\(milliseconds / 1000).\(String(repeating: "0", count: 3 - fraction.count))\(fraction)"
    }
}
