import Foundation
import GRDB
import Testing

@testable import DerbyStore

struct DurabilityTests {
    private static let rowsPerCommand = 2
    private static let acknowledgedBeforeKill = 25

    private static func writerExecutable() throws -> URL {
        let bundle = try #require(Bundle.allBundles.first { $0.bundleURL.pathExtension == "xctest" })
        let url = bundle.bundleURL.deletingLastPathComponent()
            .appendingPathComponent("DerbyAuditWriter")
        try #require(FileManager.default.isExecutableFile(atPath: url.path))
        return url
    }

    @Test func committedCommandsSurviveKillNineWithoutPartialTransactions() throws {
        let executable = try Self.writerExecutable()
        try withTemporaryFolder { root in
            let folder = root.appendingPathComponent("Crash.derby")
            try EventStore.create(at: folder).close()

            let process = Process()
            process.executableURL = executable
            process.arguments = [folder.path]
            let pipe = Pipe()
            process.standardOutput = pipe
            try process.run()

            var acknowledged = 0
            var buffer = Data()
            read: while acknowledged < Self.acknowledgedBeforeKill {
                let chunk = pipe.fileHandleForReading.availableData
                if chunk.isEmpty { break read }
                buffer.append(chunk)
                let text = String(decoding: buffer, as: UTF8.self)
                acknowledged = text.split(separator: "\n").filter { $0.hasPrefix("committed ") }.count
            }
            kill(process.processIdentifier, SIGKILL)
            process.waitUntilExit()
            #expect(process.terminationReason == .uncaughtSignal)
            #expect(acknowledged >= Self.acknowledgedBeforeKill)

            let store = try EventStore.open(at: folder)
            defer { try? store.close() }
            try store.database.read { db in
                let audit = try AuditEntryRecord.fetchAll(db)
                let byGroup = Dictionary(grouping: audit, by: \.groupID)
                #expect(byGroup.count >= acknowledged)
                for (_, rows) in byGroup {
                    #expect(rows.count == Self.rowsPerCommand)
                    #expect(rows.allSatisfy { $0.command == "write-loop" })
                }

                let names = Set(
                    try String.fetchAll(db, sql: "SELECT name FROM level WHERE name LIKE 'w-%'"))
                #expect(names.count == byGroup.count)
                for sequence in 0..<acknowledged {
                    #expect(names.contains("w-\(sequence)"))
                }
                let audited = Set(audit.compactMap(\.new).filter { $0.hasPrefix("w-") })
                #expect(audited == names)
            }
        }
    }
}
