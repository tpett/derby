import DerbyCore

struct PodiumCar: Equatable {
    var entry: EntryID
    var racerName: String
    var carNumber: Int?
    var carName: String
    /// Seconds to four decimals; `nil` when the car has no counted average.
    var averageText: String?

    init(entry: EntryID, racerName: String, carNumber: Int?, carName: String, averageText: String?) {
        self.entry = entry
        self.racerName = racerName
        self.carNumber = carNumber
        self.carName = carName
        self.averageText = averageText
    }

    init(entry: Entry, averageText: String? = nil) {
        self.entry = entry.id
        racerName = entry.racerName
        carNumber = entry.carNumber
        carName = entry.carName
        self.averageText = averageText
    }

    var caption: String {
        carNumber.map { "Car \($0) · \(carName)" } ?? carName
    }
}

struct PodiumStep: Equatable {
    var place: Int
    var cars: [PodiumCar]
}

enum AverageText {
    static func format(_ average: Average) -> String {
        let value = average.hundredMicros
        let fraction = String(value % 10_000)
        return "\(value / 10_000)." + String(repeating: "0", count: 4 - fraction.count) + fraction
    }
}

enum PodiumModel {
    static func steps(standings: Standings, entries: [Entry], awardsPerLevel: Int) -> [PodiumStep] {
        let byID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let podium = standings.rows.filter { !$0.isProvisional && $0.place <= awardsPerLevel }
        return Dictionary(grouping: podium, by: \.place)
            .sorted { $0.key < $1.key }
            .map { place, rows in
                PodiumStep(
                    place: place,
                    cars: rows.sorted { $0.entry < $1.entry }.compactMap { row in
                        byID[row.entry].map { entry in
                            PodiumCar(entry: entry, averageText: averageText(row.score))
                        }
                    })
            }
            .filter { !$0.cars.isEmpty }
    }

    private static func averageText(_ score: CarScore) -> String? {
        if case .complete(let average) = score.state { AverageText.format(average) } else { nil }
    }
}
