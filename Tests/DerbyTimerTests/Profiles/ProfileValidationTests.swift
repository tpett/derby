import Foundation
import Testing

@testable import DerbyTimer

private func issues(_ edit: (inout TimerProfile) -> Void) -> [ProfileIssue] {
    var profile = TimerProfile(id: "t", name: "T")
    profile.rules = [LineRule(kind: .result, result: ResultTemplate(entry: "{lane}={time}"))]
    edit(&profile)
    return profile.validate()
}

@Test func aMinimalProfileIsValid() {
    #expect(issues { _ in }.isEmpty)
}

private typealias Edit = @Sendable (inout TimerProfile) -> Void

private let invalidEdits: [(Edit, String, String)] = [
    ({ (p: inout TimerProfile) in p.name = "  " }, "name", "Give the profile a name."),
    (
        { (p: inout TimerProfile) in p.id = "Has Spaces" }, "id",
        "The id may use lowercase letters, digits and dashes only."
    ),
    (
        { (p: inout TimerProfile) in p.serial.baudRate = 0 }, "serial.baudRate",
        "Baud rate must be between 300 and 4,000,000."
    ),
    ({ (p: inout TimerProfile) in p.serial.dataBits = 9 }, "serial.dataBits", "Data bits must be 5, 6, 7 or 8."),
    ({ (p: inout TimerProfile) in p.serial.stopBits = 3 }, "serial.stopBits", "Stop bits must be 1 or 2."),
    (
        { (p: inout TimerProfile) in p.framing.terminators = [] }, "framing.terminators",
        "Add at least one line terminator, such as \\r\\n."
    ),
    (
        { (p: inout TimerProfile) in p.framing.terminators = ["\\r", ""] }, "framing.terminators",
        "A terminator cannot be empty."
    ),
    (
        { (p: inout TimerProfile) in p.framing.terminators = ["\\q"] }, "framing.terminators",
        "Unknown escape \\q. Use \\r, \\n, \\t, \\0, \\\\ or \\xHH."
    ),
    ({ (p: inout TimerProfile) in p.rules = [] }, "rules", "Add a rule that reads results."),
    ({ (p: inout TimerProfile) in p.noTimeAtOrAbove = 0 }, "noTimeAtOrAbove", "The no-time limit must be above zero."),
    (
        { (p: inout TimerProfile) in p.laneMap = LaneMap(reversed: true, laneCount: 0, offset: 0) },
        "laneMap.laneCount", "Lane count must be between 1 and 16."
    ),
    ({ (p: inout TimerProfile) in p.commands.reset = "\\xZ" }, "commands.reset", "\\x needs two hex digits."),
    ({ (p: inout TimerProfile) in p.version = 2 }, "version", "This profile is version 2; this app reads version 1."),
]

@Test(arguments: 0..<invalidEdits.count)
func invalidFieldsReportTheirPathAndAMessage(index: Int) {
    let (edit, field, message) = invalidEdits[index]
    #expect(issues(edit).contains(ProfileIssue(field: field, message: message)))
}

@Test(arguments: [
    ("{time}", "Add {lane} so the result knows which lane it belongs to."),
    ("{lane}", "Add {time} so the result has a time."),
    ("{lane}{lane}={time}", "{lane} can appear only once."),
    ("{lane}={time}{place}{place}", "{place} can appear only once."),
    (
        "{lane}={tim}",
        "Unknown token {tim}. Use {lane}, {time}, {place}, {place?}, {ws}, {ws?}, {word}, {word?} or {link}."
    ),
    ("{lane}={time", "A { has no closing }."),
    ("{lane}=}{time}", "A } has no opening {. Write \\} for a literal brace."),
    ("{lane}\\q{time}", "Unknown escape \\q. Use \\r, \\n, \\t, \\0, \\\\ or \\xHH."),
    ("", "Add {lane} so the result knows which lane it belongs to."),
])
func badEntryTemplatesAreExplained(entry: String, message: String) {
    let found = issues { $0.rules[0].result?.entry = entry }
    #expect(found.contains(ProfileIssue(field: "rules[0].result.entry", message: message)))
}

@Test func tooLongOrTooManyTokensAreRefusedSoMatchingStaysBounded() {
    let long = String(repeating: "{ws}", count: 40)
    let parts = issues { $0.rules[0].result?.entry = "{lane}={time}" + long }
    #expect(
        parts.contains(ProfileIssue(field: "rules[0].result.entry", message: "A template can have at most 32 parts.")))
    let huge = "{lane}={time}" + String(repeating: "x", count: 300)
    let characters = issues { $0.rules[0].result?.entry = huge }
    #expect(
        characters.contains(
            ProfileIssue(field: "rules[0].result.entry", message: "A template can be at most 200 characters.")))
}

@Test func digitPlacesNeedAFixedDecimalCountBecauseTheyWouldJoinTheTime() {
    let found = issues {
        $0.rules[0].result?.entry = "{lane}={time}{place}"
        $0.rules[0].result?.placeStyle = .numbers
    }
    #expect(
        found.contains(
            ProfileIssue(
                field: "rules[0].result.timeDecimals",
                message: "Digit places run into the time; set how many decimals the time has.")))
}

@Test func theSeparatorMustNotContainLaneOrTime() {
    let found = issues { $0.rules[0].result?.separator = "{lane}" }
    #expect(
        found.contains(
            ProfileIssue(
                field: "rules[0].result.separator", message: "The separator can use only spaces, text and {ws}.")))
}

@Test func resultRulesNeedATemplateAndGateRulesNeedALead() {
    let found = issues {
        $0.rules = [LineRule(kind: .result), LineRule(kind: .gate)]
    }
    #expect(found.contains(ProfileIssue(field: "rules[0].result", message: "A result rule needs an entry template.")))
    #expect(
        found.contains(ProfileIssue(field: "rules[1].lead", message: "A gate rule needs the text the timer sends.")))
}

@Test func compiledThrowsEveryIssueAtOnce() {
    var profile = TimerProfile(id: "BAD", name: "")
    profile.serial.dataBits = 9
    do {
        _ = try profile.compiled()
        Issue.record("expected a throw")
    } catch let error as ProfileValidationError {
        #expect(error.issues.count >= 3)
    } catch {
        Issue.record("wrong error \(error)")
    }
}

@Test func armCommandsAreValidatedAndAcceptOnlyKnownTokens() {
    let bad = issues {
        $0.commands.arm = ArmCommands(maskLane: "M{lan}\\r", maskLaneCount: 6)
    }
    #expect(
        bad.contains(
            ProfileIssue(
                field: "commands.arm.maskLane",
                message: "Unknown token {lan}. Use {lane}, {letter} or {lowerLetter}.")))
    let count = issues { $0.commands.arm = ArmCommands(maskLane: "M{lane}", maskLaneCount: 40) }
    #expect(
        count.contains(
            ProfileIssue(field: "commands.arm.maskLaneCount", message: "Lane count must be between 1 and 16.")))
}
