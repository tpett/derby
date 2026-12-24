import DerbyCore
import DerbyEngine
import DerbyStore
import DerbyTimer
import XCTest

@testable import DerbyApp

@MainActor
final class TimerScreenLogTests: XCTestCase {
    private let target = URL(fileURLWithPath: "/tmp/timer-log.txt")

    func testTheViewShowsTheNewestFiveHundredLinesOldestFirst() async throws {
        try await withSettingsFixture { f in
            try f.appendLog(600)
            let model = makeModel(makeHub(f))
            model.refreshLog()
            XCTAssertEqual(model.logLines.count, 500)
            XCTAssertTrue(try XCTUnwrap(model.logLines.first).contains("rx 1B"))
            XCTAssertEqual(model.logLines.first, expectedLine(index: 100))
            XCTAssertEqual(model.logLines.last, expectedLine(index: 599))
        }
    }

    func testAnEmptyLogShowsNoLines() async throws {
        try await withSettingsFixture { f in
            let model = makeModel(makeHub(f))
            model.refreshLog()
            XCTAssertEqual(model.logLines, [])
            XCTAssertNotNil(model.saveLogDisabledReason)
        }
    }

    func testClearHidesWhatIsShownButNotWhatIsStored() async throws {
        try await withSettingsFixture { f in
            try f.appendLog(10)
            let model = makeModel(makeHub(f))
            model.refreshLog()
            model.clearLog()
            XCTAssertEqual(model.logLines, [])
            model.refreshLog()
            XCTAssertEqual(model.logLines, [])
            let stored = try f.store.timerLog(newest: nil)
            XCTAssertEqual(stored.count, 10)
            try f.appendLog(2, from: 10)
            model.refreshLog()
            XCTAssertEqual(model.logLines, [expectedLine(index: 10), expectedLine(index: 11)])
        }
    }

    func testClearingAnEmptyViewStillHidesEarlierRowsOnly() async throws {
        try await withSettingsFixture { f in
            let model = makeModel(makeHub(f))
            model.clearLog()
            try f.appendLog(1)
            model.refreshLog()
            XCTAssertEqual(model.logLines, [expectedLine(index: 0)])
        }
    }

    func testSaveLogWritesEveryStoredLineEvenAfterClear() async throws {
        try await withSettingsFixture { f in
            try f.appendLog(600)
            let writer = RecordingLogWriter()
            let model = makeModel(makeHub(f), writer: writer)
            model.refreshLog()
            model.clearLog()
            await model.saveLog(to: target)
            let write = try XCTUnwrap(writer.writes.first)
            XCTAssertEqual(write.url, target)
            let lines = write.text.split(separator: "\n", omittingEmptySubsequences: false)
            XCTAssertEqual(lines.count, 601)
            XCTAssertEqual(lines.last, "")
            XCTAssertEqual(String(lines[0]), expectedLine(index: 0))
            XCTAssertEqual(String(lines[599]), expectedLine(index: 599))
            XCTAssertEqual(model.logStatus, "Saved 600 lines to timer-log.txt.")
            XCTAssertNil(model.error)
        }
    }

    func testTheSavedTextParsesBackIntoTheStoredTraffic() async throws {
        try await withSettingsFixture { f in
            try f.store.appendTimerLog(
                at: Timestamp(microsecondsSinceEpoch: 1_000_000), direction: .tx, bytes: Data("R\r".utf8))
            try f.store.appendTimerLog(
                at: Timestamp(microsecondsSinceEpoch: 2_000_000), direction: .rx,
                bytes: Data([0x00, 0xFF, 0x41]))
            let writer = RecordingLogWriter()
            let model = makeModel(makeHub(f), writer: writer)
            model.refreshLog()
            await model.saveLog(to: target)
            let entries = try TimerLog.parse(try XCTUnwrap(writer.writes.first).text)
            XCTAssertEqual(entries.count, 2)
            guard case .bytes(_, let firstDirection, let first) = entries[0],
                case .bytes(_, let secondDirection, let second) = entries[1]
            else { return XCTFail("expected byte entries") }
            XCTAssertEqual([firstDirection, secondDirection], [.outbound, .inbound])
            XCTAssertEqual([first, second], [Data("R\r".utf8), Data([0x00, 0xFF, 0x41])])
        }
    }

    func testAWriteFailureShowsAMessageAndKeepsTheLog() async throws {
        try await withSettingsFixture { f in
            try f.appendLog(3)
            let writer = RecordingLogWriter()
            writer.failing = true
            let model = makeModel(makeHub(f), writer: writer)
            model.refreshLog()
            await model.saveLog(to: target)
            XCTAssertNil(model.logStatus)
            XCTAssertTrue(try XCTUnwrap(model.error).hasPrefix("The log could not be saved"))
            XCTAssertEqual(model.logLines.count, 3)
        }
    }

    func testSavingAnEmptyLogWritesNothing() async throws {
        try await withSettingsFixture { f in
            let writer = RecordingLogWriter()
            let model = makeModel(makeHub(f), writer: writer)
            model.refreshLog()
            await model.saveLog(to: target)
            XCTAssertTrue(writer.writes.isEmpty)
        }
    }

    func testTheLimitIsConfigurable() async throws {
        try await withSettingsFixture { f in
            try f.appendLog(5)
            let model = TimerScreenModel(
                hub: makeHub(f), logWriter: RecordingLogWriter(), ports: FixedPorts(names: []),
                logLimit: 2)
            model.refreshLog()
            XCTAssertEqual(model.logLines, [expectedLine(index: 3), expectedLine(index: 4)])
        }
    }

    func testTheFileWriterReplacesTheFileWholeAndLeavesNoTemporaries() throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "derby-log-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "log.txt")
        try Data("old old old old".utf8).write(to: file)
        try AtomicTimerLogWriter().write("new\n", to: file)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "new\n")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["log.txt"])
    }

    func testTheFileWriterFailsWhenTheFolderIsMissing() {
        let file = FileManager.default.temporaryDirectory.appending(
            path: "derby-missing-\(UUID().uuidString)/log.txt")
        XCTAssertThrowsError(try AtomicTimerLogWriter().write("x", to: file))
    }

    private func expectedLine(index: Int) -> String {
        TimerLog.line(
            .inbound, Data([UInt8(index % 256)]),
            at: Timestamp(microsecondsSinceEpoch: Int64(index)).date)
    }
}
