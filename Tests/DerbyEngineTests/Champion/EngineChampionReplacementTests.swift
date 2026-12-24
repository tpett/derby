import DerbyCore
import DerbyStore
import Foundation
import Testing

@testable import DerbyEngine

@MainActor
struct EngineChampionReplacementTests {
    @Test func anUnracedRaceIsReplacedByDeletingEveryHeat() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            let first = try h.builtChampion()
            let proposal = try h.proposal(seed: 2)
            #expect(Set(proposal.heatsToDelete) == Set(first.heatIDs))
            #expect(proposal.heatsToVoid.isEmpty && proposal.heatsAlreadyVoided.isEmpty)
        }
    }

    @Test func aRacedHeatIsVoidedAndTheRestDeleted() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            let first = try h.builtChampion()
            let raced = try #require(try h.championHeats().first).id
            try h.acceptChampionHeat(raced)
            let proposal = try h.proposal(seed: 2)
            #expect(proposal.heatsToVoid == [Int(raced)])
            #expect(Set(proposal.heatsToDelete) == Set(first.heatIDs).subtracting([Int(raced)]))
        }
    }

    @Test func anEarlierVoidedRacedHeatStaysStoredAndIsNotVoidedAgain() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            try h.builtChampion()
            let raced = try #require(try h.championHeats().first).id
            try h.acceptChampionHeat(raced)
            let proposal = try h.proposal(seed: 2)
            try h.engine.confirm(proposal)
            let second = try h.proposal(seed: 3)
            #expect(second.heatsAlreadyVoided == [Int(raced)])
            #expect(second.heatsToVoid.isEmpty)
            #expect(!second.heatsToDelete.contains(Int(raced)))
            #expect(second.heatsToDelete.count == 5)
        }
    }

    @Test func aVoidedUnracedHeatIsDeletedNotKept() async throws {
        try await withEngine { h in
            try h.seedFiveLevels()
            try h.builtChampion()
            let heats = try h.championHeats()
            let voided = try #require(heats.first).id
            try h.store.database.write {
                try $0.execute(
                    sql: "UPDATE heat SET status = 'voided' WHERE id = ?", arguments: [voided])
            }
            try h.engine.reload()
            let proposal = try h.proposal(seed: 2)
            #expect(Set(proposal.heatsToDelete) == Set(heats.map { Int($0.id) }))
            #expect(proposal.heatsToVoid.isEmpty && proposal.heatsAlreadyVoided.isEmpty)
        }
    }
}
