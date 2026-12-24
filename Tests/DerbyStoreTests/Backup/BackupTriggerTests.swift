import Foundation
import Testing

@testable import DerbyStore

struct BackupTriggerTests {
    let schedule = BackupSchedule.standard

    @Test func intervalIsFiveMinutes() {
        #expect(schedule.interval == 5 * minute)
    }

    @Test(arguments: [nil, at(0), at(10 * hour)] as [Timestamp?])
    func acceptedHeatIsAlwaysDue(last: Timestamp?) {
        #expect(schedule.isDue(.acceptedHeat, lastBackup: last, now: at(5 * hour)))
    }

    @Test(arguments: [nil, at(0), at(10 * hour)] as [Timestamp?])
    func aManualBackupIsAlwaysDue(last: Timestamp?) {
        #expect(schedule.isDue(.manual, lastBackup: last, now: at(5 * hour)))
    }

    @Test func intervalIsDueWithNoPriorBackup() {
        #expect(schedule.isDue(.interval, lastBackup: nil, now: at(0)))
    }

    @Test(
        arguments: [(0, false), (1, false), (5 * minute - 1, false), (5 * minute, true), (6 * minute, true)]
            as [(Int64, Bool)])
    func intervalIsDueOnlyOnceFiveMinutesHavePassed(elapsed: Int64, due: Bool) {
        let last = at(hour)
        #expect(schedule.isDue(.interval, lastBackup: last, now: at(hour + elapsed)) == due)
    }

    @Test func intervalIsNotDueWhenTheClockMovedBackwards() {
        #expect(!schedule.isDue(.interval, lastBackup: at(hour), now: at(hour - 10 * minute)))
    }

    @Test func intervalHandlesExtremeValuesWithoutOverflow() {
        #expect(schedule.isDue(.interval, lastBackup: at(Int64.min), now: at(Int64.max)))
        #expect(!schedule.isDue(.interval, lastBackup: at(Int64.max), now: at(Int64.min)))
    }
}

struct BackupCoordinatorTests {
    func fixture<T>(_ body: (BackupCoordinator, BackupDestination) async throws -> T) async throws -> T {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("derby-coord-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try EventStore.create(at: root.appendingPathComponent("live.derby"))
        defer { try? store.close() }
        let destination = BackupDestination(folder: root.appendingPathComponent("Backups"))
        return try await body(BackupCoordinator(store: store, destination: destination), destination)
    }

    @Test func acceptedHeatsBackUpEveryTime() async throws {
        try await fixture { coordinator, destination in
            let first = try await coordinator.trigger(.acceptedHeat, now: at(hour))
            let second = try await coordinator.trigger(.acceptedHeat, now: at(hour + 1))
            #expect(first != nil && second != nil)
            #expect(try destination.snapshots().count == 2)
        }
    }

    @Test func intervalTriggerSkipsUntilFiveMinutesAfterTheLastBackup() async throws {
        try await fixture { coordinator, destination in
            let first = try await coordinator.trigger(.interval, now: at(hour))
            let tooSoon = try await coordinator.trigger(.interval, now: at(hour + 4 * minute))
            let due = try await coordinator.trigger(.interval, now: at(hour + 5 * minute))
            #expect(first != nil)
            #expect(tooSoon == nil)
            #expect(due != nil)
            #expect(try destination.snapshots().count == 2)
        }
    }

    @Test func aHeatBackupResetsTheIntervalClock() async throws {
        try await fixture { coordinator, _ in
            _ = try await coordinator.trigger(.interval, now: at(hour))
            _ = try await coordinator.trigger(.acceptedHeat, now: at(hour + 4 * minute))
            let skipped = try await coordinator.trigger(.interval, now: at(hour + 8 * minute))
            #expect(skipped == nil)
        }
    }
}
