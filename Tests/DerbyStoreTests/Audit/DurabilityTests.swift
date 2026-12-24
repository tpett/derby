import Foundation
import GRDB
import Testing

@testable import DerbyStore

private final class TestBundleToken {}

private final class OutputLines: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()

    func append(_ data: Data) {
        lock.lock()
        defer { lock.unlock() }
        buffer.append(data)
    }

    var lines: [String] {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: buffer, as: UTF8.self).split(separator: "\n").map(String.init)
    }
}

struct DurabilityTests {
    private static let barrier = 25
    private static let rowsPerCommand = 2

    private static func writerExecutable() throws -> URL {
        let url = Bundle(for: TestBundleToken.self).bundleURL.deletingLastPathComponent()
            .appendingPathComponent("DerbyAuditWriter")
        try #require(FileManager.default.isExecutableFile(atPath: url.path))
        return url
    }

    @Test func killNineInsideATransactionKeepsCommittedCommandsAndDropsTheOpenOne() throws {
        let executable = try Self.writerExecutable()
        try withTemporaryFolder { root in
            let folder = root.appendingPathComponent("Crash.derby")
            try EventStore.create(at: folder).close()

            let process = Process()
            process.executableURL = executable
            process.arguments = [folder.path, String(Self.barrier)]
            let pipe = Pipe()
            let output = OutputLines()
            pipe.fileHandleForReading.readabilityHandler = { output.append($0.availableData) }
            process.standardOutput = pipe
            process.standardInput = Pipe()
            try process.run()
            defer {
                pipe.fileHandleForReading.readabilityHandler = nil
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                process.waitUntilExit()
            }

            let deadline = Date().addingTimeInterval(10)
            while !output.lines.contains("barrier \(Self.barrier)"), Date() < deadline,
                process.isRunning
            {
                Thread.sleep(forTimeInterval: 0.01)
            }
            try #require(output.lines.contains("barrier \(Self.barrier)"))
            #expect(output.lines.filter { $0.hasPrefix("committed ") }.count == Self.barrier)

            kill(process.processIdentifier, SIGKILL)
            process.waitUntilExit()
            #expect(process.terminationReason == .uncaughtSignal)
            #expect(process.terminationStatus == SIGKILL)

            let store = try EventStore.open(at: folder)
            defer { try? store.close() }
            let (audit, names, title) = try store.database.read { db in
                (
                    try AuditEntryRecord.fetchAll(db),
                    try String.fetchAll(db, sql: "SELECT name FROM level WHERE name LIKE 'w-%'"),
                    try String.fetchOne(db, sql: "SELECT title FROM event")
                )
            }
            let byGroup = Dictionary(grouping: audit, by: \.groupID)
            #expect(byGroup.count == Self.barrier)
            #expect(byGroup.values.allSatisfy { $0.count == Self.rowsPerCommand })
            #expect(audit.allSatisfy { $0.command == "write-loop" })
            #expect(Set(names) == Set((0..<Self.barrier).map { "w-\($0)" }))
            #expect(title == "w-\(Self.barrier - 1)")
            #expect(!audit.contains { $0.new == "w-\(Self.barrier)" })
        }
    }
}
