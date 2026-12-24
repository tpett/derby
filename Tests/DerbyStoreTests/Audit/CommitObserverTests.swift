import Foundation
import GRDB
import Testing

@testable import DerbyStore

private final class CommitRecorder: TransactionObserver, @unchecked Sendable {
    private let lock = NSLock()
    private var pending: Set<String> = []
    private var committed: [Set<String>] = []
    private var rollbacks = 0

    var commits: [Set<String>] {
        lock.lock()
        defer { lock.unlock() }
        return committed
    }

    var rollbackCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return rollbacks
    }

    func observes(eventsOfKind eventKind: DatabaseEventKind) -> Bool { true }

    func databaseDidChange(with event: DatabaseEvent) {
        lock.lock()
        defer { lock.unlock() }
        pending.insert(event.tableName)
    }

    func databaseDidCommit(_ db: Database) {
        lock.lock()
        defer { lock.unlock() }
        committed.append(pending)
        pending = []
    }

    func databaseDidRollback(_ db: Database) {
        lock.lock()
        defer { lock.unlock() }
        rollbacks += 1
        pending = []
    }
}

private struct Boom: Error {}

struct CommitObserverTests {
    @Test func changesAndAuditRowsCommitTogetherInOneTransaction() throws {
        try withStore { store in
            let recorder = CommitRecorder()
            store.database.add(transactionObserver: recorder)
            try store.perform("edit", at: at(1)) { tx in
                var level = LevelRecord(name: "Scouts", sortOrder: 60)
                try tx.insert(&level)
                try tx.update(
                    EventRecord(title: "Spring"),
                    changes: [FieldChange(field: "title", old: "", new: "Spring")], reason: nil)
            }
            #expect(recorder.commits == [["level", "event", "audit_entry"]])
        }
    }

    @Test func aFailedCommandCommitsNothing() throws {
        try withStore { store in
            let recorder = CommitRecorder()
            store.database.add(transactionObserver: recorder)
            _ = try? store.perform("edit", at: at(1)) { tx in
                var level = LevelRecord(name: "Scouts", sortOrder: 60)
                try tx.insert(&level)
                throw Boom()
            }
            #expect(recorder.commits.isEmpty)
            #expect(recorder.rollbackCount == 1)
        }
    }
}
