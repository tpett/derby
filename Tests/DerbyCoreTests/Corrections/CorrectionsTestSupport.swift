@testable import DerbyCore

let carA = EntryID(1)
let carB = EntryID(2)
let carC = EntryID(3)
let carD = EntryID(4)

func lineup(
    heat id: Int = 1, status: HeatStatus, stage: HeatStage = .main, counts: Bool = true,
    kind: HeatKind = .scheduled, group: String = "level-1",
    lanes: [EntryID?] = [carA, carB, carC, carD], pending: Bool? = nil
) -> HeatLineup {
    HeatLineup(
        heat: Heat(
            id: id, stage: stage, kind: kind, sequence: id, counts: counts, status: status,
            pending: (pending ?? (status == .staged))
                ? PendingResult(source: .manual, lanes: []) : nil,
            hasAcceptedRuns: status == .done),
        groupKey: group, lanes: lanes)
}

func acceptedRun(
    heat: Int = 1, attempt: Int = 1, lane: Int, entry: EntryID, us: Int? = 3_000_000,
    outcome: LaneOutcome = .finished, at: Int64 = 1
) -> Run {
    Run(
        heatID: heat, attempt: attempt, lane: lane, entryID: entry, timeUs: us, outcome: outcome,
        acceptedAt: at)
}

func result(_ outcomes: LaneOutcome...) -> [LaneResult] {
    outcomes.enumerated().map {
        LaneResult(lane: $0.offset + 1, timeUs: $0.element == .finished ? 3_000_000 : nil, outcome: $0.element)
    }
}

func carIDs(_ count: Int) -> [EntryID?] {
    (0..<count).map { EntryID(Int64($0 + 1)) }
}
