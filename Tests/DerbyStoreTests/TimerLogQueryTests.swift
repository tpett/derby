import Foundation
import Testing

@testable import DerbyStore

struct TimerLogQueryTests {
    private func append(_ store: EventStore, _ count: Int) throws {
        for index in 0..<count {
            try store.appendTimerLog(
                at: at(Int64(index)), direction: index.isMultiple(of: 2) ? .rx : .tx,
                bytes: Data([UInt8(index % 256)]))
        }
    }

    @Test func anEmptyLogReadsEmpty() throws {
        try withStore { store in
            let capped = try store.timerLog(newest: 500)
            let all = try store.timerLog(newest: nil)
            #expect(capped.isEmpty && all.isEmpty)
        }
    }

    @Test func theNewestRowsComeBackOldestFirst() throws {
        try withStore { store in
            try append(store, 5)
            let rows = try store.timerLog(newest: 3)
            #expect(rows.map(\.at) == [at(2), at(3), at(4)])
            #expect(rows.map(\.bytes) == [Data([2]), Data([3]), Data([4])])
        }
    }

    @Test func aLimitAboveTheRowCountReturnsEverything() throws {
        try withStore { store in
            try append(store, 3)
            let rows = try store.timerLog(newest: 500)
            #expect(rows.count == 3)
        }
    }

    @Test func noLimitReturnsEveryRowInOrder() throws {
        try withStore { store in
            try append(store, 700)
            let rows = try store.timerLog(newest: nil)
            #expect(rows.count == 700)
            let ids = rows.compactMap(\.id)
            #expect(ids.count == 700 && ids == ids.sorted())
        }
    }

    @Test func aZeroLimitReturnsNothing() throws {
        try withStore { store in
            try append(store, 2)
            let rows = try store.timerLog(newest: 0)
            #expect(rows.isEmpty)
        }
    }

    @Test func rowsKeepDirectionAndBytesIncludingEmptyChunks() throws {
        try withStore { store in
            try store.appendTimerLog(at: at(1), direction: .tx, bytes: Data())
            try store.appendTimerLog(at: at(2), direction: .rx, bytes: Data([0, 255]))
            let rows = try store.timerLog(newest: 10)
            #expect(rows.map(\.direction) == [.tx, .rx])
            #expect(rows.map(\.bytes) == [Data(), Data([0, 255])])
        }
    }
}
