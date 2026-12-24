import Foundation

public enum TimeUnit: String, Hashable, Sendable, Codable, CaseIterable {
    case seconds, milliseconds, tenthsOfMillisecond, microseconds

    var microsecondsPerUnit: Int {
        switch self {
        case .seconds: 1_000_000
        case .milliseconds: 1_000
        case .tenthsOfMillisecond: 100
        case .microseconds: 1
        }
    }

    public var title: String {
        switch self {
        case .seconds: "Seconds (3.142)"
        case .milliseconds: "Milliseconds (3142)"
        case .tenthsOfMillisecond: "0.1 ms (31420)"
        case .microseconds: "Microseconds (3142000)"
        }
    }
}

extension TimerTime {
    /// Digits and at most one point; digits finer than a microsecond are dropped. Nil for anything else or overflow.
    public static func microseconds(fromDecimal text: some Collection<UInt8>, unit: TimeUnit) -> Int? {
        var whole = 0
        var fraction = 0
        var scale = unit.microsecondsPerUnit
        var seenPoint = false
        var seenDigit = false
        for byte in text {
            switch byte {
            case UInt8(ascii: "0")...UInt8(ascii: "9"):
                seenDigit = true
                let digit = Int(byte - UInt8(ascii: "0"))
                if seenPoint {
                    scale /= 10
                    fraction += digit * scale
                } else {
                    let (shifted, o1) = whole.multipliedReportingOverflow(by: 10)
                    let (sum, o2) = shifted.addingReportingOverflow(digit)
                    guard !o1, !o2 else { return nil }
                    whole = sum
                }
            case UInt8(ascii: "."):
                guard !seenPoint else { return nil }
                seenPoint = true
            default:
                return nil
            }
        }
        guard seenDigit else { return nil }
        let (scaled, o1) = whole.multipliedReportingOverflow(by: unit.microsecondsPerUnit)
        let (total, o2) = scaled.addingReportingOverflow(fraction)
        return o1 || o2 ? nil : total
    }
}
