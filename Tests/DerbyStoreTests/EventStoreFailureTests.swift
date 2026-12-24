import Foundation
import GRDB
import Testing

@testable import DerbyStore

@Suite("EventStoreFailure")
struct EventStoreFailureTests {
    @Test(arguments: [
        (ResultCode.SQLITE_FULL, EventStoreFailure.diskFull),
        (.SQLITE_READONLY, .readOnly),
        (.SQLITE_CANTOPEN, .cannotOpen),
        (.SQLITE_CORRUPT, .corrupt),
        (.SQLITE_NOTADB, .corrupt),
        (.SQLITE_BUSY, .busy),
        (.SQLITE_LOCKED, .busy),
    ])
    func databaseErrorsAreClassifiedByTheirResultCode(code: ResultCode, expected: EventStoreFailure) {
        #expect(EventStoreFailure(classifying: DatabaseError(resultCode: code)) == expected)
    }

    @Test func extendedResultCodesKeepTheirPrimaryMeaning() {
        let error = DatabaseError(resultCode: .SQLITE_READONLY_DBMOVED)
        #expect(EventStoreFailure(classifying: error) == .readOnly)
    }

    @Test func otherErrorsAreNotClassified() {
        #expect(EventStoreFailure(classifying: DatabaseError(resultCode: .SQLITE_CONSTRAINT)) == nil)
        #expect(EventStoreFailure(classifying: CocoaError(.fileNoSuchFile)) == nil)
    }

    @Test func openingAnExistingButUnreadablePackageIsNotReportedAsNotAnEvent() throws {
        try withTemporaryFolder { root in
            let folder = root.appendingPathComponent("e.derby")
            try EventStore.create(at: folder).close()
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: folder.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
            do {
                _ = try EventStore.open(at: folder)
                Issue.record("expected failure")
            } catch let error as EventStoreError {
                Issue.record("reported \(error) for a package that merely cannot be read")
            } catch {
                #expect((error as NSError).domain == NSCocoaErrorDomain)
            }
        }
    }

    @Test func openingAnEventInsideAnInaccessibleFolderIsNotReportedAsNotAnEvent() throws {
        try withTemporaryFolder { root in
            let parent = root.appendingPathComponent("drive")
            let folder = parent.appendingPathComponent("e.derby")
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            try EventStore.create(at: folder).close()
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: parent.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: parent.path) }
            do {
                _ = try EventStore.open(at: folder)
                Issue.record("expected failure")
            } catch let error as EventStoreError {
                Issue.record("reported \(error) for a package behind an unreadable folder")
            } catch {
                #expect((error as NSError).domain == NSCocoaErrorDomain)
            }
        }
    }

    @Test func openingAFolderWithoutADatabaseIsNotAnEvent() throws {
        try withTemporaryFolder { root in
            let folder = root.appendingPathComponent("empty.derby")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            #expect(throws: EventStoreError.notAnEvent(folder)) { try EventStore.open(at: folder) }
        }
    }
}
