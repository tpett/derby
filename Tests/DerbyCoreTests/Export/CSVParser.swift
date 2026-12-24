/// A strict RFC 4180 reader used to prove the writer's output parses back to its input.
enum CSVParser {
    struct Malformed: Error, Equatable {}

    static func parse(_ text: String) throws -> [[String]] {
        var records: [[String]] = []
        var record: [String] = []
        var field = ""
        var inQuotes = false
        var fieldWasQuoted = false
        var pendingQuote = false
        var atRecordStart = true
        var characters = text.unicodeScalars.makeIterator()
        var next = characters.next()

        func endField() {
            record.append(field)
            field = ""
            fieldWasQuoted = false
        }

        while let scalar = next {
            next = characters.next()
            if inQuotes {
                if pendingQuote {
                    pendingQuote = false
                    if scalar == "\"" {
                        field.unicodeScalars.append(scalar)
                        continue
                    }
                    inQuotes = false
                } else if scalar == "\"" {
                    pendingQuote = true
                    continue
                } else {
                    field.unicodeScalars.append(scalar)
                    continue
                }
            }
            atRecordStart = false
            switch scalar {
            case "\"":
                guard field.isEmpty, !fieldWasQuoted else { throw Malformed() }
                inQuotes = true
                fieldWasQuoted = true
            case ",":
                endField()
            case "\r":
                guard next == "\n" else { throw Malformed() }
                next = characters.next()
                endField()
                records.append(record)
                record = []
                atRecordStart = true
            case "\n":
                throw Malformed()
            default:
                guard !fieldWasQuoted else { throw Malformed() }
                field.unicodeScalars.append(scalar)
            }
        }
        if inQuotes && !pendingQuote { throw Malformed() }
        if !atRecordStart { throw Malformed() }
        return records
    }
}
