import DerbyCore
import DerbyEngine
import DerbyStore
import XCTest

@testable import DerbyApp

@MainActor
extension SettingsFixture {
    @discardableResult
    func car(
        _ number: Int?, level: Int64 = 1, body: BodyType = .wood, open: Bool = false
    ) throws -> EntryID {
        let id = try store.perform("seed-car", at: Timestamp(microsecondsSinceEpoch: 1)) { tx in
            var entry = EntryRecord(
                racerName: "Racer \(number ?? 0)", carName: "Car \(number ?? 0)", carNumber: number,
                levelID: open ? nil : LevelID(level), class: open ? .open : .official,
                bodyType: body)
            return try tx.insert(&entry)
        }
        try engine.reload()
        return EntryID(id)
    }

    func moveToOpen(_ id: EntryID) throws {
        let entry = try XCTUnwrap(engine.snapshot.roster.first { $0.id == id })
        _ = try engine.saveCheckIn(
            id,
            CheckInSave(
                details: EntryDetails(
                    racerName: entry.racerName, carName: entry.carName, levelID: entry.levelID,
                    class: .official, bodyType: entry.bodyType),
                carNumber: entry.carNumber, weight: nil, inspection: .none, moveToOpen: true))
    }

    func judges(_ count: Int) throws -> [JudgeID] {
        try (1...count).map { try engine.addJudge("Judge \($0)") }
    }
}

let creativeWoodL1 = AwardKey(
    award: .mostCreative, level: .only(LevelID(1)), bodyType: .only(.wood))
let patrioticWoodL1 = AwardKey(
    award: .mostPatriotic, level: .only(LevelID(1)), bodyType: .only(.wood))
let creativePrintedL1 = AwardKey(
    award: .mostCreative, level: .only(LevelID(1)), bodyType: .only(.printed))
let creativeWoodL2 = AwardKey(
    award: .mostCreative, level: .only(LevelID(2)), bodyType: .only(.wood))
