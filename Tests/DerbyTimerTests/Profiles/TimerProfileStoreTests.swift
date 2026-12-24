import Foundation
import Testing

@testable import DerbyTimer

private func scratch() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("profiles-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func custom(_ id: String, name: String = "Custom") -> TimerProfile {
    var profile = TimerProfile(id: id, name: name)
    profile.rules = [LineRule(kind: .result, result: ResultTemplate(entry: "{lane} {time}"))]
    return profile
}

@Test func savedProfilesAreListedByNameAndReloadIdentically() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = TimerProfileStore(directory: dir.appendingPathComponent("TimerProfiles"))
    try store.save(custom("zebra", name: "Zebra"))
    try store.save(custom("apple", name: "Apple"))
    let listing = try store.list()
    #expect(listing.profiles.map(\.name) == ["Apple", "Zebra"])
    #expect(listing.profiles[0] == custom("apple", name: "Apple"))
    #expect(listing.problems.isEmpty)
}

@Test func savingAgainReplacesTheFileAndInvalidProfilesAreRefused() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = TimerProfileStore(directory: dir)
    try store.save(custom("mine", name: "One"))
    try store.save(custom("mine", name: "Two"))
    #expect(try store.list().profiles.map(\.name) == ["Two"])
    var broken = custom("broken")
    broken.serial.dataBits = 9
    #expect(throws: ProfileValidationError.self) { try store.save(broken) }
    #expect(try store.list().profiles.count == 1)
}

@Test func aBuiltInIdCannotBeOverwritten() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = TimerProfileStore(directory: dir)
    #expect(throws: ProfileFileError.reservedId(BuiltInTimerProfiles.fastTrack.id)) {
        try store.save(custom(BuiltInTimerProfiles.fastTrack.id))
    }
}

@Test func anUnreadableFileIsReportedAndDoesNotHideTheGoodOnes() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = TimerProfileStore(directory: dir)
    try store.save(custom("good"))
    try Data("{ nope".utf8).write(to: dir.appendingPathComponent("bad.json"))
    try Data("ignored".utf8).write(to: dir.appendingPathComponent("notes.txt"))
    let listing = try store.list()
    #expect(listing.profiles.map(\.id) == ["good"])
    #expect(listing.problems.map(\.fileName) == ["bad.json"])
}

@Test func aMissingDirectoryListsEmptyAndDeleteRemovesTheFile() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = TimerProfileStore(directory: dir.appendingPathComponent("nope"))
    #expect(try store.list().profiles.isEmpty)
    let real = TimerProfileStore(directory: dir)
    try real.save(custom("gone"))
    try real.delete(id: "gone")
    #expect(try real.list().profiles.isEmpty)
    try real.delete(id: "gone")
}

@Test func duplicateGivesAFreshIdAndNameAndKeepsTheRest() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = TimerProfileStore(directory: dir)
    let copy = try store.duplicate(BuiltInTimerProfiles.champSmartLine)
    #expect(copy.id == "\(BuiltInTimerProfiles.champSmartLine.id)-copy")
    #expect(copy.name == "\(BuiltInTimerProfiles.champSmartLine.name) copy")
    #expect(copy.rules == BuiltInTimerProfiles.champSmartLine.rules)
    let second = try store.duplicate(BuiltInTimerProfiles.champSmartLine)
    #expect(second.id == "\(BuiltInTimerProfiles.champSmartLine.id)-copy-2")
    #expect(second.name == "\(BuiltInTimerProfiles.champSmartLine.name) copy 2")
    #expect(try store.list().profiles.count == 2)
}

@Test func exportThenImportRoundTripsAndImportsNeverClobber() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = TimerProfileStore(directory: dir.appendingPathComponent("lib"))
    let file = dir.appendingPathComponent("shared.json")
    try store.export(custom("shared", name: "Shared"), to: file)
    let first = try store.importProfile(from: file)
    #expect(first == custom("shared", name: "Shared"))
    let second = try store.importProfile(from: file)
    #expect(second.id == "shared-2")
    #expect(second.name == "Shared 2")
    #expect(try store.list().profiles.count == 2)
}

@Test func importingABuiltInIdOrAnInvalidFileFailsClearly() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = TimerProfileStore(directory: dir.appendingPathComponent("lib"))
    let file = dir.appendingPathComponent("x.json")
    try store.export(custom(BuiltInTimerProfiles.dtx000.id), to: file)
    let imported = try store.importProfile(from: file)
    #expect(imported.id == "\(BuiltInTimerProfiles.dtx000.id)-2")
    try Data("[1,2]".utf8).write(to: file)
    #expect(throws: ProfileFileError.self) { try store.importProfile(from: file) }
}

@Test func oversizeProfileFilesAreRefusedBeforeTheyAreRead() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = TimerProfileStore(directory: dir)
    let big = dir.appendingPathComponent("big.json")
    FileManager.default.createFile(atPath: big.path, contents: nil)
    let handle = try FileHandle(forWritingTo: big)
    try handle.truncate(atOffset: UInt64(TimerProfileStore.maximumFileBytes + 1))
    try handle.close()
    #expect(throws: ProfileFileError.tooLarge(bytes: TimerProfileStore.maximumFileBytes + 1)) {
        try store.importProfile(from: big)
    }
    let listing = try store.list()
    #expect(listing.problems.map(\.fileName) == ["big.json"])
    #expect(
        ProfileFileError.tooLarge(bytes: 300_000).message
            == "This file is 300000 bytes; profile files are limited to 262144.")
}
