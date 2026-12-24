import Foundation

/// A timer described as data: serial settings, framing, line rules and commands. Built-in and custom timers share this shape.
public struct TimerProfile: Hashable, Sendable, Codable, Identifiable {
    public static let currentVersion = 1

    public var version: Int
    public var id: String
    public var name: String
    public var notes: String
    public var serial: SerialSettings
    public var framing: ProfileFraming
    public var rules: [LineRule]
    public var timeUnit: TimeUnit
    /// Times at or above this many microseconds mean the lane did not finish; nil keeps every time.
    public var noTimeAtOrAbove: Int?
    public var laneMap: LaneMap
    public var commands: ProfileCommands
    /// The profile's `connect` command should draw a reply that a `model` rule recognises.
    public var expectsIdentification: Bool

    public static let defaultNoTimeAtOrAbove = 9_999_000

    public init(id: String, name: String) {
        version = Self.currentVersion
        self.id = id
        self.name = name
        notes = ""
        serial = SerialSettings()
        framing = ProfileFraming()
        rules = []
        timeUnit = .seconds
        noTimeAtOrAbove = Self.defaultNoTimeAtOrAbove
        laneMap = LaneMap()
        commands = ProfileCommands()
        expectsIdentification = false
    }

    private enum CodingKeys: String, CodingKey {
        case version, id, name, notes, serial, framing, rules, timeUnit, noTimeAtOrAbove, laneMap, commands
        case expectsIdentification
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.value(.version, default: Self.currentVersion)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        notes = try values.value(.notes, default: "")
        serial = try values.value(.serial, default: SerialSettings())
        framing = try values.value(.framing, default: ProfileFraming())
        rules = try values.value(.rules, default: [])
        timeUnit = try values.value(.timeUnit, default: .seconds)
        noTimeAtOrAbove =
            values.contains(.noTimeAtOrAbove)
            ? try values.decode(Int?.self, forKey: .noTimeAtOrAbove) : Self.defaultNoTimeAtOrAbove
        laneMap = try values.value(.laneMap, default: LaneMap())
        commands = try values.value(.commands, default: ProfileCommands())
        expectsIdentification = try values.value(.expectsIdentification, default: false)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(version, forKey: .version)
        try values.encode(id, forKey: .id)
        try values.encode(name, forKey: .name)
        try values.encode(notes, forKey: .notes)
        try values.encode(serial, forKey: .serial)
        try values.encode(framing, forKey: .framing)
        try values.encode(rules, forKey: .rules)
        try values.encode(timeUnit, forKey: .timeUnit)
        if let noTimeAtOrAbove {
            try values.encode(noTimeAtOrAbove, forKey: .noTimeAtOrAbove)
        } else {
            try values.encodeNil(forKey: .noTimeAtOrAbove)
        }
        try values.encode(laneMap, forKey: .laneMap)
        try values.encode(commands, forKey: .commands)
        try values.encode(expectsIdentification, forKey: .expectsIdentification)
    }
}

public struct ProfileFraming: Hashable, Sendable, Codable {
    public enum Kind: String, Hashable, Sendable, Codable, CaseIterable {
        case delimited, fixedLength, startEnd

        public var title: String {
            switch self {
            case .delimited: "Lines ending in a terminator"
            case .fixedLength: "Fixed-length records"
            case .startEnd: "Start and end bytes"
            }
        }
    }

    public var kind: Kind
    /// Escaped text; any one of them ends a line, and empty lines are skipped.
    public var terminators: [String]
    public var length: Int
    public var start: String
    public var end: String

    public init(
        kind: Kind = .delimited, terminators: [String] = ["\\r", "\\n"], length: Int = 0, start: String = "",
        end: String = ""
    ) {
        self.kind = kind
        self.terminators = terminators
        self.length = length
        self.start = start
        self.end = end
    }

    private enum CodingKeys: String, CodingKey { case kind, terminators, length, start, end }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        kind = try values.value(.kind, default: .delimited)
        terminators = try values.value(.terminators, default: ["\\r", "\\n"])
        length = try values.value(.length, default: 0)
        start = try values.value(.start, default: "")
        end = try values.value(.end, default: "")
    }
}

public enum LaneLabels: String, Hashable, Sendable, Codable, CaseIterable {
    case numbers, upperLetters, lowerLetters, auto

    public var title: String {
        switch self {
        case .numbers: "Numbers (1 2 3)"
        case .upperLetters: "Capital letters (A B C)"
        case .lowerLetters: "Lowercase letters (a b c)"
        case .auto: "Any of these"
        }
    }
}

public enum PlaceStyle: String, Hashable, Sendable, Codable, CaseIterable {
    case numbers, upperLetters, lowerLetters, bang, auto

    public var title: String {
        switch self {
        case .numbers: "Digits (1 2 3)"
        case .upperLetters: "Capital letters (A B C)"
        case .lowerLetters: "Lowercase letters (a b c)"
        case .bang: "Symbols (! \" #)"
        case .auto: "Letters or symbols"
        }
    }
}

public struct ResultTemplate: Hashable, Sendable, Codable {
    public var entry: String
    public var separator: String
    public var laneLabels: LaneLabels
    public var placeStyle: PlaceStyle
    /// Fixed decimals in the time; needed when a digit place follows it.
    public var timeDecimals: Int?
    /// Number a lane's place by its position in the line when the timer sends none.
    public var placeFromOrder: Bool

    public init(
        entry: String, separator: String = "{ws}", laneLabels: LaneLabels = .numbers, placeStyle: PlaceStyle = .auto,
        timeDecimals: Int? = nil, placeFromOrder: Bool = false
    ) {
        self.entry = entry
        self.separator = separator
        self.laneLabels = laneLabels
        self.placeStyle = placeStyle
        self.timeDecimals = timeDecimals
        self.placeFromOrder = placeFromOrder
    }

    private enum CodingKeys: String, CodingKey {
        case entry, separator, laneLabels, placeStyle, timeDecimals, placeFromOrder
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        entry = try values.decode(String.self, forKey: .entry)
        separator = try values.value(.separator, default: "{ws}")
        laneLabels = try values.value(.laneLabels, default: .numbers)
        placeStyle = try values.value(.placeStyle, default: .auto)
        timeDecimals = try values.decodeIfPresent(Int.self, forKey: .timeDecimals)
        placeFromOrder = try values.value(.placeFromOrder, default: false)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(entry, forKey: .entry)
        try values.encode(separator, forKey: .separator)
        try values.encode(laneLabels, forKey: .laneLabels)
        try values.encode(placeStyle, forKey: .placeStyle)
        try values.encodeIfPresent(timeDecimals, forKey: .timeDecimals)
        try values.encode(placeFromOrder, forKey: .placeFromOrder)
    }
}

public struct LineRule: Hashable, Sendable, Codable {
    public enum Kind: String, Hashable, Sendable, Codable, CaseIterable {
        /// A line holding every lane's result.
        case result
        /// A line holding some lanes; they are gathered until a `resultEnd` line.
        case resultPart
        case resultEnd
        case gate
        /// The rest of the line after `lead` names the timer.
        case model
        case ignore

        public var title: String {
            switch self {
            case .result: "Results line"
            case .resultPart: "Partial results line"
            case .resultEnd: "End of results"
            case .gate: "Gate opened"
            case .model: "Timer name"
            case .ignore: "Ignore"
            }
        }

        public var readsResults: Bool { self == .result || self == .resultPart }
    }

    public var kind: Kind
    /// Escaped text the line must start with; an empty lead matches every line.
    public var lead: String
    /// The whole line must equal `lead`.
    public var exact: Bool
    public var result: ResultTemplate?

    public init(kind: Kind, lead: String = "", exact: Bool = false, result: ResultTemplate? = nil) {
        self.kind = kind
        self.lead = lead
        self.exact = exact
        self.result = result
    }

    private enum CodingKeys: String, CodingKey { case kind, lead, exact, result }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        kind = try values.decode(Kind.self, forKey: .kind)
        lead = try values.value(.lead, default: "")
        exact = try values.value(.exact, default: false)
        result = try values.decodeIfPresent(ResultTemplate.self, forKey: .result)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(kind, forKey: .kind)
        try values.encode(lead, forKey: .lead)
        try values.encode(exact, forKey: .exact)
        try values.encodeIfPresent(result, forKey: .result)
    }
}

public struct ArmCommands: Hashable, Sendable, Codable {
    /// Sent first, for example one that clears every lane mask.
    public var clearMasks: String?
    /// Sent once per lane that holds no car; `{lane}`, `{letter}` or `{lowerLetter}` name the timer's lane.
    public var maskLane: String?
    public var maskLaneCount: Int
    /// Sent last, for example one that asks for the results.
    public var finally: String?

    public init(clearMasks: String? = nil, maskLane: String? = nil, maskLaneCount: Int = 6, finally: String? = nil) {
        self.clearMasks = clearMasks
        self.maskLane = maskLane
        self.maskLaneCount = maskLaneCount
        self.finally = finally
    }

    private enum CodingKeys: String, CodingKey { case clearMasks, maskLane, maskLaneCount, finally }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        clearMasks = try values.decodeIfPresent(String.self, forKey: .clearMasks)
        maskLane = try values.decodeIfPresent(String.self, forKey: .maskLane)
        maskLaneCount = try values.value(.maskLaneCount, default: 6)
        finally = try values.decodeIfPresent(String.self, forKey: .finally)
    }
}

public struct ProfileCommands: Hashable, Sendable, Codable {
    public var reset: String?
    public var forceEnd: String?
    /// Sent when the port opens.
    public var connect: String?
    public var arm: ArmCommands?

    public init(reset: String? = nil, forceEnd: String? = nil, connect: String? = nil, arm: ArmCommands? = nil) {
        self.reset = reset
        self.forceEnd = forceEnd
        self.connect = connect
        self.arm = arm
    }
}

public enum ProfileFileError: Error, Equatable, Sendable {
    case unsupportedVersion(Int)
    case unreadable(String)
    case reservedId(String)
    case tooLarge(bytes: Int)

    public var message: String {
        switch self {
        case .unsupportedVersion(let version):
            "This profile file is version \(version); this app reads version \(TimerProfile.currentVersion). Update the app to use it."
        case .unreadable(let detail): "This is not a timer profile file: \(detail)"
        case .tooLarge(let bytes):
            "This file is \(bytes) bytes; profile files are limited to \(TimerProfileStore.maximumFileBytes)."
        case .reservedId(let id): "\"\(id)\" belongs to a built-in profile. Choose another id."
        }
    }
}

extension TimerProfile {
    public static func decode(_ data: Data) throws -> TimerProfile {
        struct Probe: Decodable { var version: Int? }
        let decoder = JSONDecoder()
        do {
            if let version = try decoder.decode(Probe.self, from: data).version, version > currentVersion {
                throw ProfileFileError.unsupportedVersion(version)
            }
            return try decoder.decode(TimerProfile.self, from: data)
        } catch let error as ProfileFileError {
            throw error
        } catch let error as DecodingError {
            throw ProfileFileError.unreadable(Self.describe(error))
        } catch {
            throw ProfileFileError.unreadable(error.localizedDescription)
        }
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    private static func describe(_ error: DecodingError) -> String {
        switch error {
        case .keyNotFound(let key, _): "the \"\(key.stringValue)\" field is missing."
        case .dataCorrupted(let context): context.debugDescription
        case .typeMismatch(_, let context), .valueNotFound(_, let context):
            "\(context.codingPath.map(\.stringValue).joined(separator: ".")): \(context.debugDescription)"
        @unknown default: "unreadable JSON."
        }
    }
}
