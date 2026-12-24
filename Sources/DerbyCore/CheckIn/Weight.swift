/// Car weight in integer hundredths of an ounce.
public struct Weight: Hashable, Comparable, Sendable {
    public var hundredths: Int

    public init(hundredths: Int) { self.hundredths = hundredths }

    /// Parses decimal text such as "5", "5.0" or "5.009". Digits past the second decimal are
    /// truncated, never rounded. Returns nil for anything that is not a plain non-negative decimal.
    public init?(parsing text: String) {
        let bytes = Array(text.utf8)
        var start = 0
        var end = bytes.count
        while start < end, Self.isSpace(bytes[start]) { start += 1 }
        while end > start, Self.isSpace(bytes[end - 1]) { end -= 1 }

        var whole = 0
        var fraction = 0
        var fractionDigits = 0
        var sawDigit = false
        var inFraction = false
        for byte in bytes[start..<end] {
            if byte == UInt8(ascii: ".") {
                if inFraction { return nil }
                inFraction = true
            } else if (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) {
                sawDigit = true
                let digit = Int(byte - UInt8(ascii: "0"))
                if inFraction {
                    if fractionDigits < 2 {
                        fraction = fraction * 10 + digit
                        fractionDigits += 1
                    }
                } else {
                    let (scaled, overflow) = whole.multipliedReportingOverflow(by: 10)
                    if overflow { return nil }
                    let (sum, addOverflow) = scaled.addingReportingOverflow(digit)
                    if addOverflow { return nil }
                    whole = sum
                }
            } else {
                return nil
            }
        }
        guard sawDigit else { return nil }
        if fractionDigits == 1 { fraction *= 10 }
        let (scaled, overflow) = whole.multipliedReportingOverflow(by: 100)
        if overflow { return nil }
        let (total, addOverflow) = scaled.addingReportingOverflow(fraction)
        if addOverflow { return nil }
        self.hundredths = total
    }

    public func isWithin(limit: Weight) -> Bool { self <= limit }

    /// Two-decimal display text, for example "4.07".
    public var text: String {
        let fraction = hundredths % 100
        return "\(hundredths / 100).\(fraction < 10 ? "0" : "")\(fraction)"
    }

    public static func < (a: Self, b: Self) -> Bool { a.hundredths < b.hundredths }

    private static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || byte == 0x09 }
}
