import DerbyCore

/// What Race Control shows before putting a podium with an unresolved tie on the projector.
struct PodiumTieWarning: Equatable {
    var ties: [Tie]

    static func check(standings: Standings, awardsPerLevel: Int) -> PodiumTieWarning? {
        let affecting = standings.awardTies.filter { $0.place <= awardsPerLevel }
            .sorted { $0.place < $1.place }
        return affecting.isEmpty ? nil : PodiumTieWarning(ties: affecting)
    }

    var message: String {
        let each = ties.map {
            "Unresolved tie for \(Self.ordinal($0.place)) place between \($0.entries.count) cars."
        }
        return (each + ["Build a run-off first, or show the podium as is."]).joined(separator: " ")
    }

    static func ordinal(_ place: Int) -> String {
        let suffix =
            switch (place % 100, place % 10) {
            case (11...13, _): "th"
            case (_, 1): "st"
            case (_, 2): "nd"
            case (_, 3): "rd"
            default: "th"
            }
        return "\(place)\(suffix)"
    }
}
