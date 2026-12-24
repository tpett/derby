public enum ResultsCSV {
    public static let header = [
        "Event", "Group", "Place", "Car number", "Car", "Racer", "Body type", "Average",
        "Best run", "Status",
    ]

    public static func rows(
        title: String, levels: [Level], entries: [Entry], runs: [Run], heats: [Heat],
        runOffLineups: [Int: [EntryID]] = [:], settings: Settings
    ) -> [[String]] {
        let byID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let runsByEntry = Dictionary(grouping: runs, by: \.entryID)
        let orderedLevels = levels.compactMap { level in level.id.map { (level, $0) } }
            .sorted { ($0.0.sortOrder, $0.1) < ($1.0.sortOrder, $1.1) }
        let groups =
            orderedLevels.map { (name: $0.0.name, group: RankingGroup.level($0.1)) }
            + [(name: "Open", group: RankingGroup.open)]

        let runOffs = candidateRunOffs(heats: heats, lineups: runOffLineups)
        var rows = [header]
        for (name, group) in groups {
            let standings = Ranking.standings(
                group: group, entries: entries, runs: runs, heats: heats, runOffs: runOffs,
                settings: settings)
            for car in standings.rows {
                guard let entry = byID[car.entry] else { continue }
                let best = Scoring.fastestSingleRun(
                    in: Array(
                        Scoring.countingRuns(runs: runsByEntry[car.entry] ?? [], heats: heats).values)
                )?.finishedTimeUs
                let (average, status) = columns(for: car.score.state)
                rows.append([
                    title, name, String(car.place), entry.carNumber.map(String.init) ?? "",
                    entry.carName, entry.racerName, entry.bodyType.rawValue, average,
                    best.flatMap { Average(roundingMeanOf: [$0]) }.map(seconds) ?? "", status,
                ])
            }
        }
        return rows
    }

    /// Run-off rounds are not stored, so each is inferred: every run of consecutive non-voided
    /// run-off heats with no car in common is a candidate round, as is each heat alone. Ranking
    /// applies a round only while exactly its cars are tied, so a wrong candidate is ignored.
    private static func candidateRunOffs(
        heats: [Heat], lineups: [Int: [EntryID]]
    ) -> [RunOffRound] {
        let ordered = heats.filter { $0.stage == .runoff && $0.status != .voided }
            .sorted { ($0.sequence, $0.id) < ($1.sequence, $1.id) }
        var rounds: [RunOffRound] = []
        for start in ordered.indices {
            var cars = Set<EntryID>()
            var ids = Set<Int>()
            for heat in ordered[start...] {
                let lane = Set(lineups[heat.id] ?? [])
                guard !lane.isEmpty, cars.isDisjoint(with: lane) else { break }
                cars.formUnion(lane)
                ids.insert(heat.id)
                rounds.append(RunOffRound(tied: cars, heatIDs: ids))
            }
        }
        return rounds
    }

    public static func document(rows: [[String]]) -> String {
        rows.map(CSV.record).joined()
    }

    private static func columns(for state: CarScore.State) -> (average: String, status: String) {
        switch state {
        case .complete(let average): (seconds(average), "Complete")
        case .incomplete: ("", "Incomplete")
        case .provisional(_, let average): (average.map(seconds) ?? "", "Provisional")
        }
    }

    private static func seconds(_ average: Average) -> String {
        let (whole, fraction) = average.hundredMicros.quotientAndRemainder(dividingBy: 10_000)
        let digits = String(fraction)
        return "\(whole)." + String(repeating: "0", count: 4 - digits.count) + digits
    }
}
