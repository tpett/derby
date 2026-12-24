import DerbyCore
import DerbyEngine

@testable import DerbyApp

func ballotJudges(_ count: Int) -> [JudgeSummary] {
    (0..<count).map { JudgeSummary(id: JudgeID(Int64($0 + 1)), name: "Judge \($0 + 1)") }
}

func ballotCar(
    _ id: Int64, number: Int?, level: Int64 = 1, body: BodyType = .wood,
    class racerClass: RacerClass = .official, withdrawn: Bool = false, removed: Bool = false
) -> Entry {
    var entry = rosterEntry(
        id, number: number, racer: "Racer \(id)", car: "Car \(id)", level: level,
        class: racerClass, withdrawn: withdrawn, removed: removed)
    entry.bodyType = body
    return entry
}

func ballotReport(
    _ roster: [Entry], judges: Int, mergeLevels: Bool = false, mergeBodyTypes: Bool = false
) -> DesignAwardReport {
    var settings = Settings()
    settings.mergeLevels = mergeLevels
    settings.mergeBodyTypes = mergeBodyTypes
    return DesignAwards.resolve(
        levels: rosterLevels, entries: roster, settings: settings,
        judges: ballotJudges(judges).map(\.id), votes: [], rulings: [])
}

func ballotPages(
    _ roster: [Entry], judges: Int, mergeLevels: Bool = false, mergeBodyTypes: Bool = false,
    title: String = "Synthetic Derby"
) -> [BallotPage] {
    BallotPaginator.pages(
        title: title, judges: ballotJudges(judges),
        report: ballotReport(
            roster, judges: judges, mergeLevels: mergeLevels, mergeBodyTypes: mergeBodyTypes),
        roster: roster)
}
