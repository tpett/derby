import Foundation
import Testing

@testable import DerbyCore

private let foxes = LevelID(1)

private func car(_ id: Int64) -> Entry {
    Entry(
        id: EntryID(id), racerName: "Racer \(id)", carName: "Car \(id)", carNumber: Int(id),
        levelID: foxes, class: .official, bodyType: .wood, checkedIn: true)
}

private func fixture() -> (entries: [Entry], runs: [Run], heats: [Heat], settings: Settings) {
    var settings = Settings()
    settings.laneCount = 2
    settings.dropSlowest = false
    var heats: [Heat] = []
    var runs: [Run] = []
    for id in 1...2 {
        for lane in 1...2 {
            let heat = id * 10 + lane
            heats.append(Heat(id: heat, sequence: heat, status: .done))
            runs.append(
                Run(
                    heatID: heat, attempt: 1, lane: lane, entryID: EntryID(Int64(id)),
                    timeUs: 3_000_000, outcome: .finished, acceptedAt: 1))
        }
    }
    heats.append(Heat(id: 90, stage: .championRunoff, kind: .oneOff, sequence: 90, counts: false, status: .done))
    runs.append(
        Run(heatID: 90, attempt: 1, lane: 1, entryID: EntryID(1), timeUs: 2_900_000, outcome: .finished, acceptedAt: 2))
    runs.append(
        Run(heatID: 90, attempt: 1, lane: 2, entryID: EntryID(2), timeUs: 3_100_000, outcome: .finished, acceptedAt: 2))
    return ([car(1), car(2)], runs, heats, settings)
}

struct ChampionRoundIsolationTests {
    @Test func aChampionRunOffNeverSettlesALevelTieOverTheSameCars() {
        let f = fixture()
        let round = RunOffRound(tied: [EntryID(1), EntryID(2)], heatIDs: [90])
        let standings = Ranking.standings(
            group: .level(foxes), entries: f.entries, runs: f.runs, heats: f.heats,
            runOffs: [round], settings: f.settings)
        #expect(standings.rows.map(\.place) == [1, 1])
        #expect(standings.matchedRunOffs.isEmpty)
        #expect(standings.awardTies.count == 1)
    }
}
