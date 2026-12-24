import DerbyCore

enum RaceTimeText {
    static func hundredMicros(microseconds: Int) -> Int {
        let (whole, rest) = microseconds.quotientAndRemainder(dividingBy: 100)
        return rest >= 50 ? whole + 1 : whole
    }

    static func fourDecimals(microseconds: Int) -> String {
        AverageText.format(Average(hundredMicros: hundredMicros(microseconds: microseconds)))
    }

    static func gap(hundredMicros: Int) -> String {
        "+" + AverageText.format(Average(hundredMicros: hundredMicros))
    }
}

enum Ordinal {
    static func suffix(for number: Int) -> String {
        switch (number % 100, number % 10) {
        case (11...13, _): "TH"
        case (_, 1): "ST"
        case (_, 2): "ND"
        case (_, 3): "RD"
        default: "TH"
        }
    }

    static func spoken(_ number: Int) -> String {
        "\(number)\(suffix(for: number).lowercased())"
    }
}
