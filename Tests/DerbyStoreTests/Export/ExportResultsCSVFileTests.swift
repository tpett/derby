import Foundation
import Testing

@testable import DerbyStore

struct ExportResultsCSVFileTests {
    private func read(_ url: URL) throws -> String {
        try String(decoding: Data(contentsOf: url), as: UTF8.self)
    }

    private func twoLaneEvent(_ store: EventStore) throws {
        try setTitle(store, "Spring 2027")
        try setLaneCount(store, 2)
        try store.database.write { try $0.execute(sql: "UPDATE settings SET drop_slowest = 0") }
        try addRacedCar(store, number: 7, name: "Ada", times: [3_000_000, 3_100_000])
        try addRacedCar(store, number: nil, name: "Bo, Jr.", times: [4_000_000, 4_000_000])
    }

    @Test func writesAUTF8BOMThenTheCRLFDocumentWithTheTitle() throws {
        try withStore { store in
            try twoLaneEvent(store)
            let file = store.folder.deletingLastPathComponent().appendingPathComponent("results.csv")
            try store.exportResultsCSV(to: file)
            let bytes = try Data(contentsOf: file)
            #expect(Array(bytes.prefix(3)) == [0xEF, 0xBB, 0xBF])
            let expected = [
                "Event,Group,Place,Car number,Car,Racer,Body type,Average,Best run,Status",
                "Spring 2027,Foxes,1,7,Car of Ada,Ada,wood,3.0500,3.0000,Complete",
                "Spring 2027,Foxes,2,,\"Car of Bo, Jr.\",\"Bo, Jr.\",wood,4.0000,4.0000,Complete",
            ].map { $0 + "\r\n" }.joined()
            #expect(String(decoding: bytes.dropFirst(3), as: UTF8.self) == expected)
        }
    }

    @Test func outputIsByteForByteRepeatable() throws {
        try withStore { store in
            try twoLaneEvent(store)
            let parent = store.folder.deletingLastPathComponent()
            try store.exportResultsCSV(to: parent.appendingPathComponent("a.csv"))
            try store.exportResultsCSV(to: parent.appendingPathComponent("b.csv"))
            #expect(
                try Data(contentsOf: parent.appendingPathComponent("a.csv"))
                    == Data(contentsOf: parent.appendingPathComponent("b.csv")))
        }
    }

    @Test func anExistingFileIsNeverOverwritten() throws {
        try withStore { store in
            try twoLaneEvent(store)
            let parent = store.folder.deletingLastPathComponent()
            let file = parent.appendingPathComponent("results.csv")
            try Data("mine".utf8).write(to: file)
            #expect(throws: ExportError.destinationExists(file)) { try store.exportResultsCSV(to: file) }
            #expect(try read(file) == "mine")
            let extra = try leftovers(in: parent, besides: ["Spring 2027.derby", "results.csv"])
            #expect(extra.isEmpty)
        }
    }

    @Test func aDanglingSymlinkAtTheDestinationIsNotFollowed() throws {
        try withStore { store in
            let parent = store.folder.deletingLastPathComponent()
            let victim = parent.appendingPathComponent("victim.csv")
            let link = parent.appendingPathComponent("results.csv")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: victim)
            #expect(throws: ExportError.destinationExists(link)) { try store.exportResultsCSV(to: link) }
            #expect(!FileManager.default.fileExists(atPath: victim.path))
        }
    }

    @Test func aFailureBeforePublishLeavesNoFileAndNoTemporary() throws {
        try withStore { store in
            try twoLaneEvent(store)
            let parent = store.folder.deletingLastPathComponent()
            let hooks = failingHooks()
            #expect(throws: ExportBoom.self) {
                try store.exportResultsCSV(
                    to: parent.appendingPathComponent("results.csv"), hooks: hooks)
            }
            let extra = try leftovers(in: parent, besides: ["Spring 2027.derby"])
            #expect(extra.isEmpty)
        }
    }

    @Test func aMissingParentFolderFailsWithoutCreatingIt() throws {
        try withStore { store in
            let target = store.folder.deletingLastPathComponent()
                .appendingPathComponent("nope", isDirectory: true).appendingPathComponent("r.csv")
            #expect(throws: (any Error).self) { try store.exportResultsCSV(to: target) }
            #expect(!FileManager.default.fileExists(atPath: target.deletingLastPathComponent().path))
        }
    }

    @Test func aLargeEventExportsEveryCarInOneConsistentFile() throws {
        try withStore { store in
            try setLaneCount(store, 2)
            for number in 1...600 {
                try addRacedCar(
                    store, number: number, name: "Racer \(number)",
                    times: [3_000_000 + number * 100, 3_000_000 + number * 100],
                    level: 1 + number % 5)
            }
            let file = store.folder.deletingLastPathComponent().appendingPathComponent("big.csv")
            try store.exportResultsCSV(to: file)
            let text = String(decoding: try Data(contentsOf: file).dropFirst(3), as: UTF8.self)
            #expect(text.components(separatedBy: "\r\n").count == 602)
            #expect(text.hasSuffix("\r\n"))
        }
    }

    @Test func theExportReadsOneSnapshotWhileTheEventKeepsChanging() throws {
        try withStore { store in
            try twoLaneEvent(store)
            let file = store.folder.deletingLastPathComponent().appendingPathComponent("r.csv")
            var hooks = ExportHooks()
            hooks.afterRead = {
                try addRacedCar(store, number: 99, name: "Late", times: [1_000_000, 1_000_000])
            }
            try store.exportResultsCSV(to: file, hooks: hooks)
            #expect(!(try read(file)).contains("Late"))
        }
    }

    @Test func anAcceptedRunOffOrdersTiedCarsInTheFile() throws {
        try withStore { store in
            try setLaneCount(store, 2)
            try setTitle(store, "T")
            let first = try addRacedCar(store, number: 1, name: "Ada", times: [3_000_000, 3_000_000])
            let second = try addRacedCar(store, number: 2, name: "Bo", times: [3_000_000, 3_000_000])
            try addRunOff(store, cars: [(first, 3_200_000), (second, 3_100_000)])
            let file = store.folder.deletingLastPathComponent().appendingPathComponent("r.csv")
            try store.exportResultsCSV(to: file)
            let lines = try read(file).components(separatedBy: "\r\n")
            #expect(lines[1].hasPrefix("T,Foxes,1,2,"))
            #expect(lines[2].hasPrefix("T,Foxes,2,1,"))
        }
    }

    @Test func aRunOffHeatThatIsNoStoredRoundIsNotApplied() throws {
        try withStore { store in
            try setLaneCount(store, 2)
            try setTitle(store, "T")
            let first = try addRacedCar(store, number: 1, name: "Ada", times: [3_000_000, 3_000_000])
            let second = try addRacedCar(store, number: 2, name: "Bo", times: [3_000_000, 3_000_000])
            try addRunOff(store, cars: [(first, 3_200_000), (second, 3_100_000)], storedAsRound: false)
            let file = store.folder.deletingLastPathComponent().appendingPathComponent("r.csv")
            try store.exportResultsCSV(to: file)
            let lines = try read(file).components(separatedBy: "\r\n")
            #expect(lines[1].hasPrefix("T,Foxes,1,1,"))
            #expect(lines[2].hasPrefix("T,Foxes,1,2,"))
        }
    }

    @Test func theFileParsesOnceTheByteOrderMarkIsStripped() throws {
        try withStore { store in
            try setTitle(store, "=Spring, \"2027\"\nÜ 日本語")
            try setLaneCount(store, 2)
            try addRacedCar(store, number: 1, name: "Zoë \"Z\", Jr.", times: [3_000_000, 3_000_000])
            let file = store.folder.deletingLastPathComponent().appendingPathComponent("r.csv")
            try store.exportResultsCSV(to: file)
            let bytes = try Data(contentsOf: file)
            let rows = try CSVParser.parse(String(decoding: bytes.dropFirst(3), as: UTF8.self))
            #expect(rows.count == 2)
            #expect(rows[1][0] == "'=Spring, \"2027\"\nÜ 日本語")
            #expect(rows[1][5] == "Zoë \"Z\", Jr.")
            #expect(try CSVParser.parse(String(decoding: bytes, as: UTF8.self)).first?.first != "Event")
        }
    }
}
