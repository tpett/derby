import Foundation

/// Profiles written from published manuals. `docs/timer-integration.md` lists, per timer, which details a source states
/// and which are UNVERIFIED guesses.
public enum BuiltInTimerProfiles {
    public static let all: [TimerProfile] = [fastTrack, champSmartLine, dtx000, pdt]

    public static func profile(id: String) -> TimerProfile? { all.first { $0.id == id } }

    public static let fastTrack: TimerProfile = {
        var profile = TimerProfile(id: "fast-track", name: "Fast Track K/Q-series (Micro Wizard)")
        profile.notes =
            "Results arrive as A=3.001! B=3.002\" ... ending CR LF (new format) or LF CR (old). Baud rate is not stated in the manual."
        profile.rules = [
            LineRule(
                kind: .result,
                result: ResultTemplate(
                    entry: "{lane}={time}{place?}", laneLabels: .upperLetters, placeStyle: .bang))
        ]
        profile.commands = ProfileCommands(
            forceEnd: "RA\\r",
            arm: ArmCommands(clearMasks: "MG\\r", maskLane: "M{letter}\\r", maskLaneCount: 6))
        profile.laneMap = LaneMap(reversed: false, laneCount: 6, offset: 0)
        return profile
    }()

    public static let champSmartLine: TimerProfile = {
        var profile = TimerProfile(id: "champ-smartline", name: "Champ / SmartLine (lower-case commands)")
        profile.notes =
            "BestTrack Champ and eTekGadget SmartLine. Lane and place characters follow the timer's ol and op settings."
        profile.rules = [
            LineRule(kind: .ignore, lead: "?", exact: true),
            LineRule(
                kind: .result,
                result: ResultTemplate(entry: "{lane}={time}{place?}", laneLabels: .auto, placeStyle: .auto)),
        ]
        profile.commands = ProfileCommands(
            reset: "r\\r", forceEnd: "ra\\r",
            arm: ArmCommands(clearMasks: "om0\\r", maskLane: "om{lane}\\r", maskLaneCount: 8, finally: "rg\\r"))
        profile.laneMap = LaneMap(reversed: false, laneCount: 8, offset: 0)
        return profile
    }()

    public static let dtx000: TimerProfile = {
        var profile = TimerProfile(id: "dtx000", name: "DTX000 lane/time list (DerbyMaster-style)")
        profile.notes =
            "One line of lane time pairs in finishing order, as sent by Champ and SmartLine timers in DTX000 mode. A space resets the timer."
        profile.rules = [
            LineRule(
                kind: .result,
                result: ResultTemplate(entry: "{lane}{link}{time}", placeFromOrder: true))
        ]
        profile.commands = ProfileCommands(reset: " ")
        return profile
    }()

    public static let pdt: TimerProfile = {
        var profile = TimerProfile(id: "pdt", name: "PDT Arduino timer (GrandPrix custom settings)")
        profile.notes =
            "Commands are the custom-timer settings its author publishes for GrandPrix Race Manager. The result line layout is not published."
        profile.rules = [
            LineRule(kind: .gate, lead: "B", exact: true),
            LineRule(kind: .ignore, lead: "K", exact: true),
            LineRule(kind: .result, result: ResultTemplate(entry: "{lane}{link}{time}")),
        ]
        profile.commands = ProfileCommands(
            reset: "R", forceEnd: "F", arm: ArmCommands(clearMasks: "U", maskLane: "M{lane}", maskLaneCount: 8))
        profile.laneMap = LaneMap(reversed: false, laneCount: 8, offset: 0)
        return profile
    }()
}
