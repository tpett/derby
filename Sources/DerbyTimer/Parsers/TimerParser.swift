import Foundation

public enum ParserEvent: Sendable, Hashable {
    case model(String)
    case gateOpened
    case result([LaneResult])
}

public struct ParserDiagnostic: Sendable, Hashable {
    public let message: String

    public init(message: String) { self.message = message }
}

public protocol TimerParser: Sendable {
    var resetCommand: Data? { get }
    var forceEndCommand: Data? { get }
    /// Sent once each time the port opens.
    var connectCommand: Data? { get }
    func armCommand(lanes: Set<Int>) -> Data?
    /// Return events in wire order. `LaneResult.time` is raw; callers use `feed(_:)`.
    mutating func consume(_ bytes: Data) -> [ParserEvent]
    /// Called on every (re)connect so a line cut off by a disconnect cannot join new bytes.
    mutating func discardPartialInput()
    /// Lines the parser could not read since the last call; bounded per read.
    mutating func takeDiagnostics() -> [ParserDiagnostic]
}

extension TimerParser {
    public var connectCommand: Data? { nil }

    public mutating func takeDiagnostics() -> [ParserDiagnostic] { [] }

    public mutating func feed(_ bytes: Data) -> [ParserEvent] {
        consume(bytes).map { event in
            guard case .result(let lanes) = event else { return event }
            return .result(lanes.map { $0.applyingNoTimeRule() })
        }
    }
}

extension LaneResult {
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
