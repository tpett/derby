import DerbyCore
import DerbyStore
import DerbyTimer
import Foundation
import Testing

@testable import DerbyEngine

@MainActor
@Suite("EngineTimerLog")
struct EngineTimerLogTests {
    @Test(arguments: [(Direction.inbound, TimerDirection.rx), (.outbound, .tx)])
    func everyChunkIsLoggedWithItsDirection(direction: Direction, stored: TimerDirection) async throws {
        try await withTimerRig { rig in
            let bytes = Data([0x00, 0x41, 0x0D, 0x0A, 0xFF])
            rig.engine.handleTimerEvent(.raw(direction: direction, bytes: bytes))
            let rows = try rig.h.timerLogRows()
            #expect(rows.map(\.direction) == [stored])
            #expect(rows.map(\.bytes) == [bytes])
            #expect(rows.map(\.at) == [at(5_000)])
        }
    }

    @Test func chunksAreLoggedInArrivalOrderInBothDirections() async throws {
        try await withTimerRig { rig in
            rig.engine.handleTimerEvent(.raw(direction: .outbound, bytes: Data("R".utf8)))
            rig.engine.handleTimerEvent(.raw(direction: .inbound, bytes: Data("1".utf8)))
            rig.engine.handleTimerEvent(.raw(direction: .inbound, bytes: Data("2".utf8)))
            let rows = try rig.h.timerLogRows()
            #expect(rows.map(\.direction) == [.tx, .rx, .rx])
            #expect(rows.map(\.bytes) == [Data("R".utf8), Data("1".utf8), Data("2".utf8)])
        }
    }

    @Test func anEmptyChunkIsStillLogged() async throws {
        try await withTimerRig { rig in
            rig.engine.handleTimerEvent(.raw(direction: .inbound, bytes: Data()))
            let rows = try rig.h.timerLogRows()
            #expect(rows.map(\.bytes) == [Data()])
        }
    }

    @Test func bytesAreLoggedWhateverTheHeatIsDoing() async throws {
        try await withTimerRig { rig in
            for status in HeatStatus.allCases {
                try rig.h.addHeat(status: status, lanes: [])
            }
            rig.engine.handleTimerEvent(.raw(direction: .inbound, bytes: Data([1])))
            #expect(try rig.h.timerLogRows().count == 1)
        }
    }

    @Test func loggingBytesWritesNoAuditRowAndChangesNothingElse() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .armed)
            let before = try rig.h.auditRows().count
            rig.engine.handleTimerEvent(.raw(direction: .inbound, bytes: Data([1, 2, 3])))
            #expect(try rig.h.auditRows().count == before)
            #expect(try rig.h.heatStatus(seeded.heat) == .armed)
            #expect(try rig.h.runs(heat: seeded.heat).isEmpty)
        }
    }

    @Test func bytesAfterDetachingAreNotLogged() async throws {
        try await withTimerRig { rig in
            await rig.engine.detachTimer()
            rig.engine.handleTimerEvent(.raw(direction: .inbound, bytes: Data([1])))
            let rows = try rig.h.timerLogRows()
            #expect(rows.isEmpty)
        }
    }
}
