import DerbyCore
import DerbyEngine

struct CompletedLaneCell: Identifiable, Equatable {
    var lane: Int
    var entry: EntryID?
    var car: String
    var racer: String
    var time: String
    var outcome: LaneOutcome
    var timeUs: Int?
    var place: Int?
    var hasRun: Bool

    var id: Int { lane }

    var draft: LaneDraft {
        LaneDraft(time: timeUs.map(LaneTimeText.text(microseconds:)) ?? "", outcome: outcome)
    }
}

struct CompletedHeatRow: Identifiable, Equatable {
    var id: Int
    var title: String
    var status: HeatStatus
    var counts: Bool
    var cells: [CompletedLaneCell]

    var canEditTimes: Bool { status == .done }
    var canRerun: Bool { status == .done }
    var canVoid: Bool { status == .done }
    var canSwap: Bool { status == .done }
    var canRestore: Bool { status == .voided }

    func tooltip(expanded: Bool) -> String { expanded ? "\(title). Hide the lanes" : "\(title). \(summary)" }

    var summary: String {
        cells.map { cell in
            let place = cell.place.map { ", \(Ordinal.spoken($0))" } ?? ""
            return "Lane \(cell.lane) \(cell.car), \(cell.time)\(place)"
        }.joined(separator: "; ")
    }
}

extension CompletedHeatRow {
    func disclosureValue(expanded: Bool) -> String {
        let parts = [status.rawValue, counts ? nil : "Does not count", expanded ? "Expanded" : "Collapsed"]
        return (parts.compactMap { $0 } + (expanded ? [] : [summary])).joined(separator: ", ")
    }

    func disclosureHint(expanded: Bool, busy: Bool) -> String? {
        if busy { return nil }
        return expanded ? "Hides the lanes" : "Shows each lane's car, time and place"
    }
}

enum CompletedHeats {
    static func rows(
        heats: [ScheduledHeat], runs: [RunSnapshot], entries: [EntryID: Entry], laneCount: Int,
        name: (ScheduledHeat) -> String
    ) -> [CompletedHeatRow] {
        var latest: [Int: [Int: RunSnapshot]] = [:]
        var written: [Int: Int] = [:]
        for (index, run) in runs.enumerated() where run.isAccepted {
            written[run.heatID] = index
            if let known = latest[run.heatID]?[run.lane], known.attempt > run.attempt { continue }
            latest[run.heatID, default: [:]][run.lane] = run
        }
        return
            heats
            .filter { ($0.status == .done || $0.status == .voided) && latest[$0.id] != nil }
            .sorted { (written[$0.id]!, $0.sequence) > (written[$1.id]!, $1.sequence) }
            .map { heat in
                CompletedHeatRow(
                    id: heat.id, title: name(heat), status: heat.status, counts: heat.counts,
                    cells: cells(
                        heat, results: latest[heat.id] ?? [:], entries: entries, laneCount: laneCount))
            }
    }

    private static func cells(
        _ heat: ScheduledHeat, results: [Int: RunSnapshot], entries: [EntryID: Entry], laneCount: Int
    ) -> [CompletedLaneCell] {
        var cells = (1...max(laneCount, heat.lanes.count, 1)).compactMap { lane -> CompletedLaneCell? in
            let run = results[lane]
            let id = run?.entry ?? (heat.lanes.indices.contains(lane - 1) ? heat.lanes[lane - 1] : nil)
            guard let id else { return nil }
            let entry = entries[id]
            return CompletedLaneCell(
                lane: lane, entry: id, car: entry?.carNumber.map { "#\($0)" } ?? "No number",
                racer: entry?.racerName ?? "", time: text(run), outcome: run?.outcome ?? .finished,
                timeUs: run?.timeUs, hasRun: run != nil)
        }
        applyPlaces(&cells)
        return cells
    }

    static func preview(_ cells: [CompletedLaneCell], drafts: [Int: LaneDraft]) -> [CompletedLaneCell] {
        var shown = cells.map { cell -> CompletedLaneCell in
            guard cell.hasRun, let draft = drafts[cell.lane] else { return cell }
            var changed = cell
            changed.outcome = draft.outcome
            changed.timeUs = draft.outcome == .finished ? RaceTime(parsing: draft.time)?.microseconds : nil
            changed.time = draft.outcome == .finished ? draft.time : label(draft.outcome)
            return changed
        }
        applyPlaces(&shown)
        return shown
    }

    private static func applyPlaces(_ cells: inout [CompletedLaneCell]) {
        let places = Scoring.places(
            in: cells.map { LaneResult(lane: $0.lane, timeUs: $0.timeUs, outcome: $0.outcome) })
        for index in cells.indices { cells[index].place = places[cells[index].lane] }
    }

    private static func text(_ run: RunSnapshot?) -> String {
        guard let run else { return "—" }
        if run.outcome == .finished { return run.timeUs.map(LaneTimeText.text(microseconds:)) ?? "—" }
        return label(run.outcome)
    }

    static var outcomeOptions: [TargetOption<LaneOutcome>] {
        [LaneOutcome.finished, .dnf, .jumpedRail, .disabled].map { TargetOption($0, label($0)) }
    }

    static func label(_ outcome: LaneOutcome) -> String {
        switch outcome {
        case .finished: "Finished"
        case .dnf: "DNF"
        case .jumpedRail: "Jumped rail"
        case .disabled: "Disabled"
        }
    }
}
