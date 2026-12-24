import DerbyCore
import Foundation

enum OracleState: Equatable {
    case complete(Int)
    case incomplete(finished: Int, average: Int?)
    case provisional(finished: Int, average: Int?)

    init(_ state: CarScore.State) {
        switch state {
        case .complete(let average): self = .complete(average.hundredMicros)
        case .incomplete(let finished, let average):
            self = .incomplete(finished: finished, average: average?.hundredMicros)
        case .provisional(let finished, let average):
            self = .provisional(finished: finished, average: average?.hundredMicros)
        }
    }

    var key: [Int] {
        switch self {
        case .complete(let average): [0, average]
        case .incomplete(let finished, let average): average.map { [1, -finished, $0] } ?? [3]
        case .provisional(_, let average): average.map { [2, $0] } ?? [4]
        }
    }

    var isProvisional: Bool {
        if case .provisional = self { return true }
        return false
    }
}

struct OracleRow: Equatable {
    var entry: EntryID
    var place: Int
    var state: OracleState
    var splitByRunOff: Bool

    init(entry: EntryID, place: Int, state: OracleState, splitByRunOff: Bool) {
        self.entry = entry
        self.place = place
        self.state = state
        self.splitByRunOff = splitByRunOff
    }

    init(_ row: RankedCar) {
        self.init(
            entry: row.entry, place: row.place, state: OracleState(row.score.state),
            splitByRunOff: row.settledByRunOff)
    }
}

struct OracleTie: Hashable {
    var place: Int
    var entries: [EntryID]
}

struct OracleStandings {
    var rows: [OracleRow]
    var awardTies: [OracleTie]
}

struct StandingsOracle {
    let raw: RawEvent

    init(_ raw: RawEvent) { self.raw = raw }

    func roundedMean(_ times: [Int]) -> Int? {
        guard !times.isEmpty else { return nil }
        let divisor = times.count * 100
        return (2 * times.reduce(0, +) + divisor) / (2 * divisor)
    }

    private func countingRuns(of entry: EntryID) -> [Run?] {
        let counting = Set(
            raw.heats.filter { $0.counts && $0.status != .voided && $0.stage == .main }.map(\.id))
        return (1...raw.settings.laneCount).map { lane in
            raw.runs.filter {
                $0.entryID == entry && $0.lane == lane && $0.acceptedAt != nil
                    && counting.contains($0.heatID)
            }.max { ($0.acceptedAt!, $0.attempt, $0.heatID) < ($1.acceptedAt!, $1.attempt, $1.heatID) }
        }
    }

    func state(_ entry: EntryID) -> OracleState {
        let lanes = countingRuns(of: entry)
        let times = lanes.compactMap { $0 }.compactMap { $0.outcome == .finished ? $0.timeUs : nil }
        guard !lanes.contains(where: { $0 == nil }) else {
            return .provisional(finished: times.count, average: roundedMean(times))
        }
        var kept = times
        var unfinished = lanes.count - times.count
        if raw.settings.dropSlowest {
            if unfinished > 0 {
                unfinished -= 1
            } else if let slowest = kept.max(), let index = kept.firstIndex(of: slowest) {
                kept.remove(at: index)
            }
        }
        if unfinished == 0, let average = roundedMean(kept) { return .complete(average) }
        return .incomplete(finished: times.count, average: roundedMean(times))
    }

    func bestRun(_ entry: EntryID) -> Int? {
        countingRuns(of: entry).compactMap { $0 }.compactMap {
            $0.outcome == .finished ? $0.timeUs : nil
        }.min()
    }

    private func members(_ group: RankingGroup) -> [EntryID] {
        raw.entries.filter { entry in
            guard !entry.isWithdrawn, !entry.isRemoved else { return false }
            switch group {
            case .level(let id): return entry.class == .official && entry.levelID == id
            case .open: return entry.class == .open
            case .allLevels: return entry.class == .official && entry.levelID != nil
            case .champion: return false
            }
        }.map(\.id)
    }

    func standings(_ group: RankingGroup) -> OracleStandings {
        var cars = members(group).map { ($0, state($0)) }
        if group == .open { cars.removeAll { $0.1.isProvisional } }
        cars.sort { $0.1.key == $1.1.key ? $0.0 < $1.0 : $0.1.key.lexicographicallyPrecedes($1.1.key) }

        var rows: [OracleRow] = []
        var ties: [OracleTie] = []
        let rounds = chronological(raw.rounds)
        var start = 0
        while start < cars.count {
            var end = start + 1
            while end < cars.count, cars[end].1.key == cars[start].1.key { end += 1 }
            let tied = Array(cars[start..<end])
            let settled = !tied[0].1.isProvisional
            let groups =
                tied.count > 1 && settled
                ? split(Set(tied.map(\.0)), rounds) : [tied.map(\.0)]
            var next = start + 1
            for ids in groups {
                for id in ids {
                    rows.append(
                        OracleRow(
                            entry: id, place: next, state: tied.first { $0.0 == id }!.1,
                            splitByRunOff: groups.count > 1))
                }
                if ids.count > 1, settled, group != .allLevels, next <= raw.settings.awardsPerLevel {
                    ties.append(OracleTie(place: next, entries: ids.sorted()))
                }
                next += ids.count
            }
            start = end
        }
        return OracleStandings(rows: rows, awardTies: ties)
    }

    private func chronological(_ rounds: [RunOffRound]) -> [RunOffRound] {
        func key(_ round: RunOffRound) -> (Int64, [Int]) {
            let accepted = raw.runs.filter { round.heatIDs.contains($0.heatID) }.compactMap(\.acceptedAt)
            return (accepted.min() ?? .max, round.heatIDs.sorted())
        }
        return rounds.sorted {
            let (a, b) = (key($0), key($1))
            return a.0 == b.0 ? a.1.lexicographicallyPrecedes(b.1) : a.0 < b.0
        }
    }

    private func split(_ tied: Set<EntryID>, _ rounds: [RunOffRound]) -> [[EntryID]] {
        for (index, round) in rounds.enumerated() where round.tied == tied {
            guard let order = runOffOrder(round), order.count > 1 else { continue }
            let later = Array(rounds[(index + 1)...])
            return order.flatMap { $0.count > 1 ? split(Set($0), later) : [$0] }
        }
        return [tied.sorted()]
    }

    private func runOffOrder(_ round: RunOffRound) -> [[EntryID]]? {
        let live = Set(
            raw.heats.filter {
                round.heatIDs.contains($0.id) && $0.stage == .runoff && $0.status != .voided
            }.map(\.id))
        var latest: [EntryID: Run] = [:]
        for car in round.tied {
            let runs = raw.runs.filter {
                $0.entryID == car && $0.acceptedAt != nil && live.contains($0.heatID)
            }
            guard
                let last = runs.max(by: {
                    ($0.acceptedAt!, $0.attempt, $0.heatID) < ($1.acceptedAt!, $1.attempt, $1.heatID)
                })
            else { return nil }
            latest[car] = last
        }
        let finished = Set(latest.values.compactMap { $0.outcome == .finished ? $0.timeUs : nil })
        var groups = finished.sorted().map { time in
            latest.filter { $0.value.outcome == .finished && $0.value.timeUs == time }.keys.sorted()
        }
        let unfinished = latest.filter { $0.value.outcome != .finished || $0.value.timeUs == nil }
            .keys.sorted()
        if !unfinished.isEmpty { groups.append(unfinished) }
        return groups
    }

    func csv() -> String {
        let header = [
            "Event", "Group", "Place", "Car number", "Car", "Racer", "Body type", "Average",
            "Best run", "Status",
        ]
        var lines = [header]
        let levels = raw.levels.compactMap { level in level.id.map { (level, $0) } }
            .sorted { ($0.0.sortOrder, $0.1) < ($1.0.sortOrder, $1.1) }
        let groups =
            levels.map { (name: $0.0.name, group: RankingGroup.level($0.1)) }
            + [(name: "Open", group: RankingGroup.open)]
        for (name, group) in groups {
            for row in standings(group).rows {
                let entry = raw.entries.first { $0.id == row.entry }!
                var average = ""
                var status = ""
                switch row.state {
                case .complete(let value): (average, status) = (fixed(value), "Complete")
                case .incomplete: status = "Incomplete"
                case .provisional(_, let value):
                    (average, status) = (value.map(fixed) ?? "", "Provisional")
                }
                let best = bestRun(row.entry).flatMap { roundedMean([$0]) }.map(fixed) ?? ""
                lines.append([
                    raw.title, name, String(row.place), entry.carNumber.map(String.init) ?? "",
                    entry.carName, entry.racerName, entry.bodyType.rawValue, average, best, status,
                ])
            }
        }
        return lines.map { $0.joined(separator: ",") + "\r\n" }.joined()
    }

    private func fixed(_ hundredMicros: Int) -> String {
        let fraction = String(hundredMicros % 10_000)
        return "\(hundredMicros / 10_000)." + String(repeating: "0", count: 4 - fraction.count) + fraction
    }
}
