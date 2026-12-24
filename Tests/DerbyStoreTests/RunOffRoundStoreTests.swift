import DerbyCore
import Foundation
import GRDB
import Testing

@testable import DerbyStore

struct RunOffRoundStoreTests {
    private func seedCarsAndHeats(_ store: EventStore, cars: Int = 3, heats: Int = 2) throws {
        try store.database.write { db in
            for number in 1...cars {
                try db.execute(
                    sql: """
                        INSERT INTO entry (racer_name, car_name, car_number, class, body_type)
                        VALUES ('R', 'C', ?, 'open', 'wood')
                        """, arguments: [number])
            }
            for sequence in 1...heats {
                try db.execute(
                    sql: """
                        INSERT INTO heat (stage, group_key, sequence, kind, counts, status)
                        VALUES ('runoff', 'open', ?, 'one_off', 0, 'queued')
                        """, arguments: [sequence])
            }
        }
    }

    @discardableResult
    private func insertRound(
        _ store: EventStore, method: LaneAssignmentMethod = .randomDraw, seed: UInt64? = 7,
        cars: [Int64], heats: [Int64], command: String = "build-run-off"
    ) throws -> Int64 {
        try store.perform(command, at: at(50)) { tx in
            var round = RunOffRoundRecord(method: method, seed: seed, createdAt: tx.at)
            let id = try tx.insert(&round, reason: "draw")
            for car in cars { try tx.insertRunOffEntry(RunOffRoundEntryRecord(roundID: id, entryID: car)) }
            for heat in heats { try tx.insertRunOffHeat(RunOffRoundHeatRecord(roundID: id, heatID: heat)) }
            return id
        }
    }

    @Test func aRoundLoadsWithItsCarsHeatsAndTheDraw() throws {
        try withStore { store in
            try seedCarsAndHeats(store)
            let id = try insertRound(store, seed: .max, cars: [3, 1, 2], heats: [2, 1])
            let rounds = try store.loadRunOffRounds()
            #expect(rounds.count == 1)
            #expect(rounds[0].record.id == id)
            #expect(rounds[0].record.method == .randomDraw)
            #expect(rounds[0].record.seed == .max)
            #expect(rounds[0].record.createdAt == at(50))
            #expect(rounds[0].entries == [EntryID(1), EntryID(2), EntryID(3)])
            #expect(rounds[0].heatIDs == [1, 2])
            #expect(
                rounds[0].round == RunOffRound(tied: [EntryID(1), EntryID(2), EntryID(3)], heatIDs: [1, 2]))
        }
    }

    @Test func aJudgesChoiceHasNoSeed() throws {
        try withStore { store in
            try seedCarsAndHeats(store)
            try insertRound(store, method: .judgeChoice, seed: nil, cars: [1, 2], heats: [1])
            #expect(try store.loadRunOffRounds().map(\.record.seed) == [nil])
        }
    }

    @Test func aRandomDrawWithoutASeedIsRefused() throws {
        try withStore { store in
            #expect(throws: DatabaseError.self) {
                try insertRound(store, seed: nil, cars: [], heats: [])
            }
        }
    }

    @Test func aHeatBelongsToOneRoundAndACarToOneRoundOnce() throws {
        try withStore { store in
            try seedCarsAndHeats(store)
            let first = try insertRound(store, cars: [1, 2], heats: [1])
            #expect(throws: DatabaseError.self) {
                try insertRound(store, cars: [1, 2], heats: [1])
            }
            #expect(throws: DatabaseError.self) {
                try store.perform("dup", at: at(1)) { tx in
                    try tx.insertRunOffEntry(RunOffRoundEntryRecord(roundID: first, entryID: 1))
                }
            }
            #expect(try store.loadRunOffRounds().count == 1)
        }
    }

    @Test func rowsRefuseCarsAndHeatsThatDoNotExist() throws {
        try withStore { store in
            try seedCarsAndHeats(store)
            #expect(throws: DatabaseError.self) {
                try insertRound(store, cars: [99], heats: [1])
            }
            #expect(throws: DatabaseError.self) {
                try insertRound(store, cars: [1], heats: [99])
            }
        }
    }

    @Test func theRoundAndEveryMembershipAreAuditedInOneGroup() throws {
        try withStore { store in
            try seedCarsAndHeats(store)
            let id = try insertRound(store, seed: 42, cars: [1, 2], heats: [1])
            let rows = try store.database.read { try AuditEntryRecord.order(Column("id")).fetchAll($0) }
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(
                rows.map(\.entity) == [
                    "run_off_round", "run_off_round_entry", "run_off_round_entry", "run_off_round_heat",
                ])
            #expect(rows[0].entityID == id && rows[0].reason == "draw")
            #expect(rows[1...2].map(\.new) == ["1", "2"])
            #expect(rows[1...2].allSatisfy { $0.field == "entry" && $0.entityID == id })
            #expect(rows[3].field == "heat" && rows[3].new == "1")
        }
    }

    @Test func roundsLoadInCreationOrder() throws {
        try withStore { store in
            try seedCarsAndHeats(store, cars: 4, heats: 2)
            let first = try insertRound(store, cars: [1, 2], heats: [1])
            let second = try insertRound(store, cars: [3, 4], heats: [2])
            #expect(try store.loadRunOffRounds().compactMap(\.record.id) == [first, second])
        }
    }
}
