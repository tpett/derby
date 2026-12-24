import Foundation

public enum ParserEvent: Sendable, Hashable {
    case model(String)
    case gateOpened
    case result([LaneResult])
}

/// Protocol knowledge for one timer model: bytes in, events out; commands out.
public protocol TimerParser: Sendable {
    /// nil if the timer needs no command.
    var resetCommand: Data? { get }
    /// nil if the timer cannot end a race early; Race Control then disables "Force end".
    var forceEndCommand: Data? { get }
    func armCommand(lanes: Set<Int>) -> Data?
    /// Return events in wire order. `LaneResult.time` is raw; callers use `feed(_:)`.
    mutating func consume(_ bytes: Data) -> [ParserEvent]
    /// Called on every (re)connect so a line cut off by a disconnect cannot join new bytes.
    mutating func discardPartialInput()
}

extension TimerParser {
    public mutating func feed(_ bytes: Data) -> [ParserEvent] {
        consume(bytes).map { event in
            guard case .result(let lanes) = event else { return event }
            return .result(lanes.map { $0.applyingNoTimeRule() })
        }
    }
}

extension LaneResult {
    /// Some timers report 0.000 or 9.999 for a lane with no car or no finish.
    public func applyingNoTimeRule() -> LaneResult {
        guard let time, TimerTime.isNoTime(microseconds: time) else { return self }
        return LaneResult(lane: lane, time: nil, place: place)
    }
}

public enum TimerTime {
    public static let noTimeSentinels: Set<Int> = [0, 9_999_000]

    public static func isNoTime(microseconds: Int) -> Bool {
        noTimeSentinels.contains(microseconds)
    }

    /// Decimal seconds ("3.001", ".5", "12") to microseconds. Digits only, at most six fractional
    /// digits; nil for anything else or on overflow.
    public static func microseconds(fromSeconds text: String) -> Int? {
        var whole = 0
        var fraction = 0
        var fractionDigits = 0
        var seenPoint = false
        var seenDigit = false
        for byte in text.utf8 {
            switch byte {
            case UInt8(ascii: "0")...UInt8(ascii: "9"):
                seenDigit = true
                let digit = Int(byte - UInt8(ascii: "0"))
                if seenPoint {
                    guard fractionDigits < 6 else { return nil }
                    fraction = fraction * 10 + digit
                    fractionDigits += 1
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
        for _ in fractionDigits..<6 { fraction *= 10 }
        let (scaled, o1) = whole.multipliedReportingOverflow(by: 1_000_000)
        let (total, o2) = scaled.addingReportingOverflow(fraction)
        return o1 || o2 ? nil : total
    }
}

/// Splits a byte stream into lines on CR or LF, dropping empty lines.
public struct LineBuffer: Sendable {
    public static let maximumLineLength = 4096

    private var pending: [UInt8] = []
    private var discarding = false

    public init() {}

    public mutating func append(_ data: Data) -> [String] {
        var lines: [String] = []
        for byte in data {
            if byte == 0x0D || byte == 0x0A {
                if !pending.isEmpty && !discarding {
                    lines.append(String(decoding: pending, as: UTF8.self))
                }
                pending.removeAll(keepingCapacity: true)
                discarding = false
            } else if !discarding {
                pending.append(byte)
                if pending.count > Self.maximumLineLength {
                    pending.removeAll(keepingCapacity: true)
                    discarding = true
                }
            }
        }
        return lines
    }

    public mutating func clear() {
        pending.removeAll(keepingCapacity: true)
        discarding = false
    }
}
