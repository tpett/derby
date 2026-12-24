import DerbyStore
import GRDB
import XCTest

@testable import DerbyApp

@MainActor
final class EventSessionErrorCopyTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appending(
            path: "derby-errors-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path)
        try? FileManager.default.removeItem(at: root)
    }

    private struct Opaque: Error, CustomStringConvertible {
        var description: String { "Opaque(secret: 7)" }
    }

    func testCreateAndOpenFailuresNameTheirOperation() {
        let create = EventSessionError.classify(Opaque(), during: .create)
        let open = EventSessionError.classify(Opaque(), during: .open)
        XCTAssertEqual(create.title, "Couldn’t Create Event")
        XCTAssertEqual(open.title, "Couldn’t Open Event")
        XCTAssertEqual(EventSessionError.alreadyExists(root).title, "Couldn’t Create Event")
        XCTAssertEqual(EventSessionError.notAnEvent(root).title, "Couldn’t Open Event")
    }

    func testUnknownFailuresNeverLeakSwiftDescriptions() {
        for operation in [EventOperation.create, .open] {
            let message = EventSessionError.classify(Opaque(), during: operation).message
            XCTAssertFalse(message.contains("Opaque"))
            XCTAssertFalse(message.contains("secret"))
        }
    }

    func testPermissionFailuresSayWhatToDoNext() {
        let denied = CocoaError(.fileWriteNoPermission)
        let create = EventSessionError.classify(denied, during: .create).message
        XCTAssertTrue(create.contains("permission"))
        XCTAssertTrue(create.contains("different location"))
        let posix = EventSessionError.classify(POSIXError(.EACCES), during: .open).message
        XCTAssertTrue(posix.contains("permission"))
    }

    func testDiskFullFailuresSayToFreeSpace() {
        for error in [CocoaError(.fileWriteOutOfSpace) as Error, POSIXError(.ENOSPC)] {
            let message = EventSessionError.classify(error, during: .create).message
            XCTAssertTrue(message.contains("full"), message)
            XCTAssertTrue(message.contains("Free up space"), message)
        }
    }

    func testMissingLocationFailuresSayToReconnect() {
        for error in [CocoaError(.fileNoSuchFile) as Error, POSIXError(.ENOENT)] {
            let message = EventSessionError.classify(error, during: .open).message
            XCTAssertTrue(message.contains("Reconnect"), message)
        }
    }

    func testCreateIntoAFolderThatCannotBeWrittenIsReportedAsAPermissionProblem() throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: root.path)
        let session = EventSession(recents: RecentEvents(storage: NoStorage()), home: root)
        let form = CreateEventForm(title: "Locked", parent: root.appending(path: "inside"), home: root)
        XCTAssertFalse(session.attemptCreate(form))
        XCTAssertEqual(session.createError?.title, "Couldn’t Create Event")
        XCTAssertTrue(session.createError?.message.contains("permission") ?? false)
    }

    func testACreateFailureStaysOnTheCreateSheetNotTheMainWindow() throws {
        let session = EventSession(recents: RecentEvents(storage: NoStorage()), home: root)
        try session.create(CreateEventForm(title: "One", parent: root, home: root))
        XCTAssertFalse(
            session.attemptCreate(CreateEventForm(title: "One", parent: root, home: root)))
        XCTAssertNotNil(session.createError)
        XCTAssertNil(session.lastError)
    }

    func testAnOpenFailureStaysOnTheMainWindow() {
        let session = EventSession(recents: RecentEvents(storage: NoStorage()), home: root)
        XCTAssertFalse(session.attemptOpen(root.appending(path: "Nope.derby")))
        XCTAssertNotNil(session.lastError)
        XCTAssertNil(session.createError)
    }
}

@MainActor
final class EventSessionDatabaseErrorTests: XCTestCase {
    private func failingSession(_ error: Error) -> EventSession {
        EventSession(
            recents: RecentEvents(storage: NoStorage()),
            storeFactory: EventStoreFactory(create: { _ in throw error }, open: { _ in throw error }))
    }

    private let folder = URL(filePath: "/tmp/derby-never-created/E.derby", directoryHint: .isDirectory)

    private func createMessage(_ code: ResultCode) -> String {
        let session = failingSession(DatabaseError(resultCode: code))
        let form = CreateEventForm(title: "E", parent: folder.deletingLastPathComponent(), home: folder)
        _ = session.attemptCreate(form)
        return session.createError?.message ?? ""
    }

    private func openMessage(_ code: ResultCode) -> String {
        let session = failingSession(DatabaseError(resultCode: code))
        _ = session.attemptOpen(folder)
        return session.lastError?.message ?? ""
    }

    func testDiskFullDuringCreateAndOpenSaysToFreeSpace() {
        XCTAssertTrue(createMessage(.SQLITE_FULL).contains("Free up space"))
        XCTAssertTrue(openMessage(.SQLITE_FULL).contains("Free up space"))
    }

    func testReadOnlyDatabasesSayTheLocationIsReadOnly() {
        XCTAssertTrue(createMessage(.SQLITE_READONLY).contains("read-only"))
        XCTAssertTrue(openMessage(.SQLITE_READONLY).contains("read-only"))
    }

    func testCannotOpenSaysToCheckTheDriveAndAccess() {
        XCTAssertTrue(createMessage(.SQLITE_CANTOPEN).contains("writable"))
        XCTAssertTrue(openMessage(.SQLITE_CANTOPEN).contains("drive"))
    }

    func testCorruptDatabasesPointToRestoreFromBackup() {
        XCTAssertTrue(openMessage(.SQLITE_CORRUPT).contains("Restore From Backup"))
        XCTAssertTrue(openMessage(.SQLITE_NOTADB).contains("Restore From Backup"))
    }

    func testBusyDatabasesSayAnotherProgramHasTheEvent() {
        XCTAssertTrue(openMessage(.SQLITE_BUSY).contains("in use"))
        XCTAssertTrue(openMessage(.SQLITE_LOCKED).contains("in use"))
    }

    func testDatabaseErrorsNeverShowRawText() {
        for code in [ResultCode.SQLITE_FULL, .SQLITE_CORRUPT, .SQLITE_IOERR] {
            XCTAssertFalse(openMessage(code).contains("SQLite"))
        }
    }

    func testAReadOnlyVolumeIsReportedAsReadOnly() {
        let error = CocoaError(.fileWriteVolumeReadOnly)
        XCTAssertTrue(EventSessionError.classify(error, during: .create).message.contains("read-only"))
    }
}

private struct NoStorage: RecentEventsStoring {
    func load() -> [String] { [] }
    func save(_ paths: [String]) {}
}
