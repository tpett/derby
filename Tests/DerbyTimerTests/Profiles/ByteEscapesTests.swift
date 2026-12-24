import Testing

@testable import DerbyTimer

@Test(arguments: [
    ("RST\\r\\n", [0x52, 0x53, 0x54, 0x0D, 0x0A]),
    ("\\x02A\\x03", [0x02, 0x41, 0x03]),
    ("a\\tb\\\\c", [0x61, 0x09, 0x62, 0x5C, 0x63]),
    ("\\0", [0x00]),
    ("{x}", [0x7B, 0x78, 0x7D]),
    ("", []),
])
func escapesDecodeToBytes(text: String, expected: [UInt8]) throws {
    #expect(try ByteEscapes.decode(text) == expected)
}

@Test(arguments: [
    ("\\", "A backslash needs a character after it."),
    ("\\q", "Unknown escape \\q. Use \\r, \\n, \\t, \\0, \\\\ or \\xHH."),
    ("\\x4", "\\x needs two hex digits."),
    ("\\xZZ", "\\x needs two hex digits."),
    ("é", "Only ASCII characters can be typed; use \\xHH for byte 0xE9."),
])
func malformedEscapesExplainThemselves(text: String, message: String) {
    #expect(throws: ByteEscapeError(message: message)) { try ByteEscapes.decode(text) }
}

@Test func encodeShowsControlBytesAsEscapes() throws {
    let bytes: [UInt8] = [0x41, 0x0D, 0x0A, 0x09, 0x5C, 0x02, 0xE9, 0x00]
    #expect(ByteEscapes.encode(bytes) == "A\\r\\n\\t\\\\\\x02\\xE9\\0")
    #expect(try ByteEscapes.decode(ByteEscapes.encode(bytes)) == bytes)
}
