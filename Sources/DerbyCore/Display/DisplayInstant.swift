/// A point on a clock the caller injects. Only differences matter.
public struct DisplayInstant: Hashable, Comparable, Sendable {
    public var microseconds: Int64

    public init(microseconds: Int64) {
        self.microseconds = microseconds
    }

    public static func < (a: Self, b: Self) -> Bool { a.microseconds < b.microseconds }

    /// Saturates at the largest instant; a negative `seconds` counts as zero.
    func adding(seconds: Int) -> DisplayInstant {
        let (high, low) = UInt64(max(0, seconds)).multipliedFullWidth(by: 1_000_000)
        let headroom = UInt64(bitPattern: Int64.max &- microseconds)
        guard high == 0, low < headroom else { return DisplayInstant(microseconds: .max) }
        return DisplayInstant(microseconds: microseconds &+ Int64(bitPattern: low))
    }

    /// Nil when the difference does not fit in an `Int64`.
    func microseconds(since earlier: DisplayInstant) -> Int64? {
        let (difference, overflow) = microseconds.subtractingReportingOverflow(earlier.microseconds)
        return overflow ? nil : difference
    }
}
