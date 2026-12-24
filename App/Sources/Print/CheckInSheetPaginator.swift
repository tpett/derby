import DerbyCore

struct CheckInSheetRow: Equatable {
    var number: String
    var racerName: String
    var carName: String
    var level: String
}

struct CheckInSheetPage: Equatable {
    var title: String
    var number: Int
    var count: Int
    var rows: [CheckInSheetRow]
    var emptyMessage: String?
}

enum CheckInSheetPaginator {
    static let rowsPerPage = 18
    static let emptyMessage = "No racers registered yet."

    static func pages(
        title: String, roster: [Entry], levels: [Level], weightLimit: Weight
    ) -> [CheckInSheetPage] {
        let rows = RosterListing.rows(
            roster: roster, levels: levels, weightLimit: weightLimit, filter: RosterFilter()
        )
        .filter { $0.chip != .withdrawn }
        .map {
            CheckInSheetRow(
                number: $0.carNumber.map(String.init) ?? "", racerName: $0.racerName,
                carName: $0.carName, level: $0.levelText)
        }
        guard !rows.isEmpty else {
            return [
                CheckInSheetPage(
                    title: title, number: 1, count: 1, rows: [], emptyMessage: emptyMessage)
            ]
        }
        let count = (rows.count + rowsPerPage - 1) / rowsPerPage
        return (0..<count).map { index in
            let start = index * rowsPerPage
            return CheckInSheetPage(
                title: title, number: index + 1, count: count,
                rows: Array(rows[start..<min(start + rowsPerPage, rows.count)]),
                emptyMessage: nil)
        }
    }
}
