import Foundation

public struct ByteEscapeError: Error, Equatable, Sendable {
    public let message: String
}

/// Typed text for bytes: `\r \n \t \0 \\ \xHH`, plus `\{` and `\}` for templates. ASCII only; other bytes use `\xHH`.
public enum ByteEscapes {
    public static func decode(_ text: String) throws -> [UInt8] {
        var bytes: [UInt8] = []
        var scalars = text.unicodeScalars.makeIterator()
        while let scalar = scalars.next() {
            guard scalar.value < 0x80 else {
                throw ByteEscapeError(
                    message: scalar.value <= 0xFF
                        ? "Only ASCII characters can be typed; use \\xHH for byte 0x\(hex(UInt8(scalar.value)))."
                        : "Only ASCII characters can be typed.")
            }
            guard scalar == "\\" else {
                bytes.append(UInt8(scalar.value))
                continue
            }
            guard let next = scalars.next() else {
                throw ByteEscapeError(message: "A backslash needs a character after it.")
            }
            switch next {
            case "r": bytes.append(0x0D)
            case "n": bytes.append(0x0A)
            case "t": bytes.append(0x09)
            case "0": bytes.append(0x00)
            case "\\", "{", "}": bytes.append(UInt8(next.value))
            case "x":
                guard let high = scalars.next().flatMap(hexValue), let low = scalars.next().flatMap(hexValue) else {
                    throw ByteEscapeError(message: "\\x needs two hex digits.")
                }
                bytes.append(high << 4 | low)
            default:
                throw ByteEscapeError(message: "Unknown escape \\\(next). Use \\r, \\n, \\t, \\0, \\\\ or \\xHH.")
            }
        }
        return bytes
    }

    public static func encode(_ bytes: some Sequence<UInt8>) -> String {
        var text = ""
        for byte in bytes {
            switch byte {
            case 0x0D: text += "\\r"
            case 0x0A: text += "\\n"
            case 0x09: text += "\\t"
            case 0x00: text += "\\0"
            case 0x5C: text += "\\\\"
            case 0x20...0x7E: text.unicodeScalars.append(Unicode.Scalar(byte))
            default: text += "\\x" + hex(byte)
            }
        }
        return text
    }

    private static func hexValue(_ scalar: Unicode.Scalar) -> UInt8? {
        guard scalar.isASCII else { return nil }
        return UInt8(String(scalar), radix: 16)
    }

    private static func hex(_ byte: UInt8) -> String {
        let digits = Array("0123456789ABCDEF")
        return String([digits[Int(byte >> 4)], digits[Int(byte & 0x0F)]])
    }
}
