import DerbyCore
import DerbyStore
import Foundation
import GRDB

@testable import DerbyEngine

extension EngineHarness {
    func entry(_ id: Int64) throws -> EntryRecord {
        try store.database.read { try EntryRecord.fetchOne($0, key: id)! }
    }

    func entryCount() throws -> Int {
        try store.database.read { try EntryRecord.fetchCount($0) }
    }

    func rows(_ command: String) throws -> [AuditEntryRecord] {
        try auditRows().filter { $0.command == command }
    }

    func setUpOpenClass(enabled: Bool) throws {
        try engine.updateSettings { $0.openClassEnabled = enabled }
    }
}

func details(
    racer: String = "Pat Example", car: String = "Rocket", level: Int64? = 1,
    class racerClass: RacerClass = .official, body: BodyType = .wood
) -> EntryDetails {
    EntryDetails(
        racerName: racer, carName: car, levelID: level.map(LevelID.init), class: racerClass,
        bodyType: body)
}
