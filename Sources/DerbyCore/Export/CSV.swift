/// RFC 4180 encoding with CRLF record ends.
public enum CSV {
    /// Spreadsheets run a cell starting with one of these as a formula, so such a cell gets a
    /// leading apostrophe. The apostrophe is visible when the text is read back as data.
    private static let formulaTriggers: Set<Unicode.Scalar> = ["=", "+", "-", "@", "\t", "\r"]
    private static let needsQuotes: Set<Unicode.Scalar> = [",", "\"", "\r", "\n"]

    public static func field(_ text: String) -> String {
        var scalars = text.unicodeScalars
        if let first = scalars.first, formulaTriggers.contains(first) {
            scalars.insert("'", at: scalars.startIndex)
        }
        guard scalars.contains(where: needsQuotes.contains) else { return String(scalars) }
        var quoted = "\""
        for scalar in scalars {
            if scalar == "\"" { quoted.unicodeScalars.append("\"") }
            quoted.unicodeScalars.append(scalar)
        }
        return quoted + "\""
    }

    public static func record(_ fields: [String]) -> String {
        fields.map(field).joined(separator: ",") + "\r\n"
    }
}
