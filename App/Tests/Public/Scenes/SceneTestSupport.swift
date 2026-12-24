import DerbyCore
import Foundation

@testable import DerbyApp

let sceneLevels = [
    Level(id: LevelID(1), name: "Foxes", sortOrder: 0),
    Level(id: LevelID(2), name: "Hawks", sortOrder: 1),
]

func sceneEntry(
    _ id: Int64, racer: String? = nil, car: String? = nil, number: Int? = nil,
    level: LevelID? = LevelID(2), open: Bool = false, withdrawn: Bool = false, removed: Bool = false
) -> Entry {
    Entry(
        id: EntryID(id), racerName: racer ?? "Racer \(id)", carName: car ?? "Car \(id) name",
        carNumber: number ?? Int(id) + 10, levelID: open ? nil : level,
        class: open ? .open : .official, bodyType: .wood,
        withdrawnAt: withdrawn ? Date(timeIntervalSince1970: 1) : nil,
        removedAt: removed ? Date(timeIntervalSince1970: 1) : nil)
}

func sceneHeat(
    _ id: Int, sequence: Int? = nil, stage: HeatStage = .main, kind: HeatKind = .scheduled,
    status: HeatStatus = .queued, lanes: [Int64?] = [1, 2, 3, 4]
) -> SceneHeat {
    SceneHeat(
        id: id, stage: stage, kind: kind, sequence: sequence ?? id, status: status,
        lanes: lanes.map { $0.map(EntryID.init) })
}
