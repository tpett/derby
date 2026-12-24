import Foundation
import Testing

@testable import DerbyTimer

@Test(arguments: BuiltInTimerProfiles.all)
func everyBuiltInProfileIsValidAndSurvivesAJSONRoundTrip(profile: TimerProfile) throws {
    #expect(profile.validate().isEmpty)
    #expect(try TimerProfile.decode(profile.encoded()) == profile)
}

@Test func builtInIdsAreUniqueAndNamesAreNotEmpty() {
    let ids = BuiltInTimerProfiles.all.map(\.id)
    #expect(Set(ids).count == ids.count)
    #expect(BuiltInTimerProfiles.all.allSatisfy { !$0.name.isEmpty })
}

@Test func aHandWrittenMinimalFileFillsInDefaults() throws {
    let json = """
        {"version":1,"id":"my-timer","name":"My timer",
         "rules":[{"kind":"result","result":{"entry":"{lane} {time}"}}]}
        """
    let profile = try TimerProfile.decode(Data(json.utf8))
    #expect(profile.serial == SerialSettings(baudRate: 9600, dataBits: 8, parity: .none, stopBits: 1))
    #expect(profile.framing.kind == .delimited)
    #expect(profile.timeUnit == .seconds)
    #expect(profile.validate().isEmpty)
}

@Test func encodedFilesAreStableAndHumanReadable() throws {
    let data = try BuiltInTimerProfiles.fastTrack.encoded()
    let text = String(decoding: data, as: UTF8.self)
    #expect(text.contains("\n"))
    #expect(try BuiltInTimerProfiles.fastTrack.encoded() == data)
    #expect(text.contains("\"version\" : 1"))
}

@Test func aNewerFileVersionIsRefusedWithAClearMessage() {
    let json = #"{"version":2,"id":"x","name":"X","rules":[]}"#
    #expect(throws: ProfileFileError.unsupportedVersion(2)) { try TimerProfile.decode(Data(json.utf8)) }
    #expect(
        ProfileFileError.unsupportedVersion(2).message
            == "This profile file is version 2; this app reads version 1. Update the app to use it.")
}

@Test(arguments: ["not json", "[]", #"{"version":1}"#, #"{"version":1,"id":"x","name":"X","rules":[{"kind":"nope"}]}"#])
func unreadableFilesThrowAProfileFileError(json: String) {
    #expect(throws: ProfileFileError.self) { try TimerProfile.decode(Data(json.utf8)) }
}
