import Foundation

public protocol TimerLogSink: Sendable {
    func write(_ line: String)
}

public enum TimerLogEntry: Sendable, Hashable {
    case bytes(timestamp: String, direction: Direction, data: Data)
    case event(timestamp: String, text: String)
}

public enum TimerLogError: Error, Equatable, Sendable {
    case malformedLine(number: Int)
}

/// Line format, one per event:
/// `<UTC ISO-8601 ms> <rx|tx> <n>B <hex bytes> |<printable ASCII, "." otherwise>|`
/// `<UTC ISO-8601 ms> evt <text>`
public enum TimerLog {
    private static let hexDigits = Array("0123456789ABCDEF")

    public static func line(_ direction: Direction, _ data: Data, at date: Date) -> String {
        var hex = ""
        var printable = ""
        hex.reserveCapacity(data.count * 3)
        for (index, byte) in data.enumerated() {
            if index > 0 { hex.append(" ") }
            hex.append(hexDigits[Int(byte >> 4)])
            hex.append(hexDigits[Int(byte & 0x0F)])
            printable.append(
                (0x20..<0x7F).contains(byte) ? Character(UnicodeScalar(byte)) : ".")
        }
        let tag = direction == .inbound ? "rx" : "tx"
        return "\(timestamp(date)) \(tag) \(data.count)B \(hex) |\(printable)|"
    }

    public static let openedEvent = "opened"

    public static func isOpenedEvent(_ text: String) -> Bool {
        text == openedEvent || text.hasPrefix(openedEvent + " ")
    }

    public static func isDisconnectEvent(_ text: String) -> Bool {
        text == "closed" || text == "disconnected" || text.hasPrefix("disconnected ")
    }

    public static func eventLine(_ text: String, at date: Date) -> String {
        "\(timestamp(date)) evt \(text)"
    }

    public static func parse(_ text: String) throws -> [TimerLogEntry] {
        var entries: [TimerLogEntry] = []
        for (index, raw) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let line = raw.hasSuffix("\r") ? raw.dropLast() : raw
            if line.isEmpty { continue }
            guard let entry = parseLine(line) else {
                throw TimerLogError.malformedLine(number: index + 1)
            }
            entries.append(entry)
        }
        return entries
    }

    private static func timestamp(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }

    private static func parseLine(_ line: Substring) -> TimerLogEntry? {
        let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].hasSuffix("Z") else { return nil }
        let stamp = String(parts[0])
        switch parts[1] {
        case "evt":
            return .event(timestamp: stamp, text: String(parts[2]))
        case "rx", "tx":
            let direction: Direction = parts[1] == "rx" ? .inbound : .outbound
            guard let data = parseBytes(parts[2]) else { return nil }
            return .bytes(timestamp: stamp, direction: direction, data: data)
        default:
            return nil
        }
    }

    /// `<n>B <hex> |<ascii>|`; the count is authoritative so the ASCII column may hold anything.
    private static func parseBytes(_ rest: Substring) -> Data? {
        let fields = rest.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
        guard fields.count == 2, fields[0].hasSuffix("B"),
            let count = Int(fields[0].dropLast()), count >= 0
        else { return nil }
        var data = Data()
        var tail = fields[1]
        if count == 0 {
            return tail.hasPrefix(" |") || tail.hasPrefix("|") ? data : nil
        }
        for _ in 0..<count {
            let token = tail.prefix(2)
            guard token.count == 2, let byte = UInt8(token, radix: 16) else { return nil }
            data.append(byte)
            tail = tail.dropFirst(2)
            if tail.first == " " { tail = tail.dropFirst() }
        }
        return tail.hasPrefix("|") && tail.hasSuffix("|") && tail.count >= 2 ? data : nil
    }
}

public final class FileTimerLog: TimerLogSink, @unchecked Sendable {
    private let handle: FileHandle
    private let lock = NSLock()

    public init(url: URL) throws {
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
    }

    deinit { try? handle.close() }

    public func write(_ line: String) {
        lock.withLock { try? handle.write(contentsOf: Data((line + "\n").utf8)) }
    }
}
