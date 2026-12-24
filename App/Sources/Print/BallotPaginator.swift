import DerbyCore
import DerbyEngine

struct BallotCar: Equatable {
    var number: String
    var racerName: String
    var carName: String
}

struct BallotPage: Equatable {
    var title: String
    var judge: String
    var groupLabel: String
    var awards: [String]
    var part: Int
    var parts: Int
    var number: Int
    var count: Int
    var cars: [BallotCar]
}

enum BallotPaginator {
    static let carsPerPage = 16
    static let noJudgesReason = "Add a judge to print ballots."
    static let noAwardsReason =
        "No design awards yet. Awards appear once an Official car is in an enabled level."

    static func blocker(judges: [JudgeSummary], report: DesignAwardReport) -> String? {
        if judges.isEmpty { return noJudgesReason }
        if report.awards.isEmpty { return noAwardsReason }
        return nil
    }

    static func pages(
        title: String, judges: [JudgeSummary], report: DesignAwardReport, roster: [Entry]
    ) -> [BallotPage] {
        guard blocker(judges: judges, report: report) == nil else { return [] }
        let entries = Dictionary(roster.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var groups: [(label: String, awards: [DesignAwardResult])] = []
        for award in report.awards {
            if let index = groups.firstIndex(where: {
                $0.awards[0].key.level == award.key.level
                    && $0.awards[0].key.bodyType == award.key.bodyType
            }) {
                groups[index].awards.append(award)
            } else {
                groups.append((award.groupLabel, [award]))
            }
        }
        var sheets: [BallotPage] = []
        for judge in judges {
            for group in groups {
                let cars = group.awards[0].eligible.compactMap { entries[$0] }
                    .sorted {
                        if $0.carNumber != $1.carNumber {
                            return ($0.carNumber ?? .max) < ($1.carNumber ?? .max)
                        }
                        return $0.id < $1.id
                    }
                    .map {
                        BallotCar(
                            number: $0.carNumber.map(String.init) ?? "", racerName: $0.racerName,
                            carName: $0.carName)
                    }
                let parts = max(1, (cars.count + carsPerPage - 1) / carsPerPage)
                for part in 0..<parts {
                    sheets.append(
                        BallotPage(
                            title: title, judge: judge.name, groupLabel: group.label,
                            awards: group.awards.map(\.title), part: part + 1, parts: parts,
                            number: 0, count: 0,
                            cars: Array(cars[part * carsPerPage..<min((part + 1) * carsPerPage, cars.count)])))
                }
            }
        }
        return sheets.enumerated().map { index, sheet in
            var numbered = sheet
            numbered.number = index + 1
            numbered.count = sheets.count
            return numbered
        }
    }

    @MainActor
    static func pages(engine: RaceEngine) -> [BallotPage] {
        let snapshot = engine.snapshot
        return pages(
            title: snapshot.event.title, judges: snapshot.judging.judges,
            report: snapshot.judging.report, roster: snapshot.roster)
    }
}
