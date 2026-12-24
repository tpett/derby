import Testing

@testable import DerbyCore

struct ExportCSVTests {
    @Test func plainFieldsAreNotQuoted() {
        #expect(CSV.field("Ada Lovelace") == "Ada Lovelace")
        #expect(CSV.field("") == "")
        #expect(CSV.field(" padded ") == " padded ")
    }

    @Test(arguments: [
        ("a,b", "\"a,b\""),
        ("say \"hi\"", "\"say \"\"hi\"\"\""),
        ("two\nlines", "\"two\nlines\""),
        ("two\r\nlines", "\"two\r\nlines\""),
        ("carriage\rreturn", "\"carriage\rreturn\""),
        ("\"", "\"\"\"\""),
    ])
    func specialCharactersAreQuoted(input: String, expected: String) {
        #expect(CSV.field(input) == expected)
    }

    @Test func recordsEndWithCRLF() {
        #expect(CSV.record(["a", "b,c", ""]) == "a,\"b,c\",\r\n")
        #expect(CSV.record([]) == "\r\n")
    }

    @Test(arguments: ["=", "+", "-", "@", "\t", "\r"])
    func leadingFormulaCharactersAreNeutralised(lead: String) throws {
        let cell = CSV.field("\(lead)SUM(A1)")
        let value = try #require(try CSVParser.parse(cell + "\r\n").first?.first)
        #expect(value == "'\(lead)SUM(A1)")
    }

    @Test(arguments: ["a=1", "a+b", " =x", "1-2", "x@y", "'=x", "é=1"])
    func formulaCharactersAwayFromTheStartAreKept(text: String) {
        #expect(CSV.field(text) == text)
    }

    @Test func aGuardedFieldStillQuotesItsSpecialCharacters() throws {
        let value = try #require(try CSVParser.parse(CSV.field("=A1,\"x\"") + "\r\n").first?.first)
        #expect(value == "'=A1,\"x\"")
    }

    @Test func everyAwkwardValueParsesBackUnchanged() throws {
        let values = [
            "plain", "", "a,b", "q\"q", "line\nbreak", "crlf\r\nbreak", "😀 Ünïcødé 日本語",
            " lead", "trail ", ",", "\"\"", "\n", "a\"\"b,\"c\"",
        ]
        for width in 1...3 {
            let rows = values.indices.map { start in
                (0..<width).map { values[(start + $0) % values.count] }
            }
            let text = rows.map(CSV.record).joined()
            #expect(try CSVParser.parse(text) == rows)
        }
    }

    @Test func parserRejectsMalformedInput() {
        #expect(throws: CSVParser.Malformed.self) { try CSVParser.parse("a,b\n") }
        #expect(throws: CSVParser.Malformed.self) { try CSVParser.parse("\"open\r\n") }
        #expect(throws: CSVParser.Malformed.self) { try CSVParser.parse("a\"b\r\n") }
        #expect(throws: CSVParser.Malformed.self) { try CSVParser.parse("a,b") }
    }
}
