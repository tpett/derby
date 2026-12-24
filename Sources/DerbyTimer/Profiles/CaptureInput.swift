import Foundation

public enum CaptureInputError: Error, Equatable, Sendable {
    case oddHexDigits
    case invalidHex(String)
    case invalidEscape(String)
    case notATimerLog(line: Int)

    public var message: String {
        switch self {
        case .oddHexDigits: "The hex has an odd number of digits; each byte needs two."
        case .invalidHex(let token): "\"\(token)\" is not a hex byte."
        case .invalidEscape(let detail): detail
        case .notATimerLog(let line): "Line \(line) is not a timer log line."
        }
    }
}

/// Turns what the operator pastes or opens into the bytes to test a profile against.
public enum CaptureInput {
    public enum Format: String, CaseIterable, Sendable {
        case hex, text, timerLog

        public var title: String {
            switch self {
            case .hex: "Hex bytes"
            case .text: "Text with \\r \\n escapes"
            case .timerLog: "Saved timer log"
            }
        }
    }

    public static func bytes(from text: String, format: Format) throws -> Data {
        switch format {
        case .text:
            do { return Data(try ByteEscapes.decode(text)) } catch let error as ByteEscapeError {
                throw CaptureInputError.invalidEscape(error.message)
            }
        case .hex: return try hexBytes(text)
        case .timerLog: return try inboundBytes(ofLog: text)
        }
    }

    private static func hexBytes(_ text: String) throws -> Data {
        var cleaned = text.replacingOccurrences(of: "0x", with: " ", options: .caseInsensitive)
        cleaned = String(cleaned.map { $0 == "," ? " " : $0 })
        var digits = ""
        for token in cleaned.split(whereSeparator: \.isWhitespace) {
            guard token.allSatisfy(\.isHexDigit) else { throw CaptureInputError.invalidHex(String(token)) }
            digits += token
        }
        guard digits.count.isMultiple(of: 2) else { throw CaptureInputError.oddHexDigits }
        var data = Data()
        var index = digits.startIndex
        while index < digits.endIndex {
            let next = digits.index(index, offsetBy: 2)
            data.append(UInt8(digits[index..<next], radix: 16) ?? 0)
            index = next
        }
        return data
    }

    private static func inboundBytes(ofLog text: String) throws -> Data {
        try segments(fromLog: text).reduce(into: Data()) { $0.append($1) }
    }

    /// The inbound bytes of each connection in a saved log; every `opened` event starts a new one, and bytes after a disconnect are ignored as the live adapter ignores them.
    public static func segments(fromLog text: String) throws -> [Data] {
        do {
            var segments = [Data()]
            var connected = true
            for entry in try TimerLog.parse(text) {
                switch entry {
                case .event(_, let event) where TimerLog.isOpenedEvent(event):
                    segments.append(Data())
                    connected = true
                case .event(_, let event) where TimerLog.isDisconnectEvent(event): connected = false
                case .bytes(_, .inbound, let bytes) where connected: segments[segments.count - 1].append(bytes)
                default: break
                }
            }
            return segments.filter { !$0.isEmpty }
        } catch TimerLogError.malformedLine(let number) {
            throw CaptureInputError.notATimerLog(line: number)
        }
    }
}

public enum HexDump {
    /// `0000  41 3D ...  A=...` with sixteen bytes a row.
    public static func lines(_ data: Data, bytesPerLine: Int = 16) -> [String] {
        let digits = Array("0123456789ABCDEF")
        var rows: [String] = []
        var offset = 0
        while offset < data.count {
            let chunk = data.dropFirst(offset).prefix(bytesPerLine)
            var hex = ""
            for (index, byte) in chunk.enumerated() {
                if index > 0 { hex += " " }
                hex.append(digits[Int(byte >> 4)])
                hex.append(digits[Int(byte & 0x0F)])
            }
            hex += String(repeating: " ", count: bytesPerLine * 3 - 1 - hex.count)
            let ascii = String(chunk.map { (0x20..<0x7F).contains($0) ? Character(UnicodeScalar($0)) : "." })
            rows.append(String(format: "%04X", offset) + "  " + hex + "  " + ascii)
            offset += bytesPerLine
        }
        return rows
    }
}
