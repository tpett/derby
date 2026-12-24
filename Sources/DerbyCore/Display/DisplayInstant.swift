/// A point on a clock the caller injects. Only differences matter.
public struct DisplayInstant: Hashable, Comparable, Sendable {
    public var microseconds: Int64

    public init(microseconds: Int64) {
        self.microseconds = microseconds
    }

    public static func < (a: Self, b: Self) -> Bool { a.microseconds < b.microseconds }

    /// Saturates at the largest instant; a negative `seconds` counts as zero.
    func adding(seconds: Int) -> DisplayInstant {
        let (micros, tooBig) = Int64(max(0, seconds)).multipliedReportingOverflow(by: 1_000_000)
        let (sum, overflow) = microseconds.addingReportingOverflow(tooBig ? Int64.max : micros)
        return DisplayInstant(microseconds: overflow ? Int64.max : sum)
    }

    /// Nil when the difference does not fit in an `Int64`.
    func microseconds(since earlier: DisplayInstant) -> Int64? {
        let (difference, overflow) = microseconds.subtractingReportingOverflow(earlier.microseconds)
        return overflow ? nil : difference
    }
}
