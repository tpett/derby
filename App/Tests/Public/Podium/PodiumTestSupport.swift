import AppKit
import DerbyCore
import Foundation

@testable import DerbyApp

let hawksLevel = LevelID(2)
let foxesLevel = LevelID(1)

func car(
    _ id: Int64, name: String? = nil, number: Int? = nil, level: LevelID? = hawksLevel,
    body: BodyType = .wood, racerClass: RacerClass = .official
) -> Entry {
    Entry(
        id: EntryID(id), racerName: name ?? "Racer \(id)", carName: "Car \(id) name",
        carNumber: number, levelID: racerClass == .open ? nil : level, class: racerClass,
        bodyType: body)
}

/// Each car races every lane once, in its own heat, so scores are exactly `laneTimesUs`.
func standings(
    _ group: RankingGroup = .level(hawksLevel), entries: [Entry],
    laneTimesUs: [Int64: [Int]], laneCount: Int = 2, awardsPerLevel: Int = 3
) -> Standings {
    var runs: [Run] = []
    var heats: [Heat] = []
    var heatID = 0
    for (id, times) in laneTimesUs.sorted(by: { $0.key < $1.key }) {
        for (index, time) in times.enumerated() {
            heatID += 1
            heats.append(Heat(id: heatID, sequence: heatID, status: .done, hasAcceptedRuns: true))
            runs.append(
                Run(
                    heatID: heatID, attempt: 1, lane: index + 1, entryID: EntryID(id),
                    timeUs: time, outcome: .finished, acceptedAt: Int64(heatID)))
        }
    }
    var settings = Settings()
    settings.laneCount = laneCount
    settings.dropSlowest = false
    settings.awardsPerLevel = awardsPerLevel
    return Ranking.standings(
        group: group, entries: entries, runs: runs, heats: heats, settings: settings)
}

struct InMemoryPhotoProvider: PhotoProvider {
    var photos: [EntryID: Data] = [:]

    func hasPhoto(for entry: EntryID) -> Bool { photos[entry] != nil }
    func photoImage(for entry: EntryID) -> NSImage? { photos[entry].flatMap { NSImage(data: $0) } }
}

func podiumStep(_ place: Int, cars ids: [Int64]) -> PodiumStep {
    PodiumStep(
        place: place,
        cars: ids.map {
            PodiumCar(entry: EntryID($0), racerName: "Racer \($0)", carNumber: nil, carName: "C", averageText: "3.0000")
        })
}
