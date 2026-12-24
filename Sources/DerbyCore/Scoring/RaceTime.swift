/// A run time in integer microseconds, parsed from typed seconds.
public struct RaceTime: Hashable, Sendable {
    public static let maxWholeSeconds = 999

    public var microseconds: Int

    /// Parses decimal seconds such as "3", "3.0412" or ".5". Digits past the sixth decimal are
    /// truncated, never rounded. Nil for anything else, for zero, and for 1000 seconds or more.
    public init?(parsing text: String) {
        var whole = 0
        var fraction = 0
        var fractionDigits = 0
        var sawDigit = false
        var inFraction = false
        let bytes = Array(text.utf8)
        var start = 0
        var end = bytes.count
        while start < end, Self.isSpace(bytes[start]) { start += 1 }
        while end > start, Self.isSpace(bytes[end - 1]) { end -= 1 }
        for byte in bytes[start..<end] {
            if byte == UInt8(ascii: ".") {
                if inFraction { return nil }
                inFraction = true
            } else if (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) {
                sawDigit = true
                let digit = Int(byte - UInt8(ascii: "0"))
                if inFraction {
                    if fractionDigits < 6 {
                        fraction = fraction * 10 + digit
                        fractionDigits += 1
                    }
                } else {
                    whole = whole * 10 + digit
                    if whole > Self.maxWholeSeconds { return nil }
                }
            } else {
                return nil
            }
        }
        guard sawDigit else { return nil }
        for _ in fractionDigits..<6 { fraction *= 10 }
        let total = whole * 1_000_000 + fraction
        guard total > 0 else { return nil }
        microseconds = total
    }

    private static func isSpace(_ byte: UInt8) -> Bool {
        byte == UInt8(ascii: " ") || byte == UInt8(ascii: "\t")
    }
}
