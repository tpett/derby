import DerbyTimer
import Foundation

/// The timer's stored settings, kept as JSON in the settings row's `timer_settings` column.
public struct TimerSettings: Equatable, Sendable, Codable {
    public static let defaultResultTimeoutSeconds = 30

    /// Nil means the identity mapping.
    public var sensors: [Int]?
    /// Seconds after the gate opens before the operator is offered keep waiting, enter by hand or re-run.
    public var resultTimeoutSeconds = TimerSettings.defaultResultTimeoutSeconds

    /// Now Racing lists lanes from the highest to the lowest; nothing else changes.
    public var reverseLaneOrder = false

    /// The timer profile chosen for this event, kept whole so the event is self-contained after a restore.
    public var profile: TimerProfile?

    private enum CodingKeys: String, CodingKey {
        case sensors, resultTimeoutSeconds, reverseLaneOrder, profile
    }

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        sensors = try values.decodeIfPresent([Int].self, forKey: .sensors)
        resultTimeoutSeconds =
            try values.decodeIfPresent(Int.self, forKey: .resultTimeoutSeconds)
            ?? Self.defaultResultTimeoutSeconds
        reverseLaneOrder = try values.decodeIfPresent(Bool.self, forKey: .reverseLaneOrder) ?? false
        profile = try values.decodeIfPresent(TimerProfile.self, forKey: .profile)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encodeIfPresent(sensors, forKey: .sensors)
        try values.encode(resultTimeoutSeconds, forKey: .resultTimeoutSeconds)
        if reverseLaneOrder { try values.encode(true, forKey: .reverseLaneOrder) }
        try values.encodeIfPresent(profile, forKey: .profile)
    }

    public func laneMapping(laneCount: Int) -> TimerLaneMapping {
        (sensors.flatMap { TimerLaneMapping(sensors: $0) } ?? TimerLaneMapping(laneCount: laneCount))
            .resized(to: laneCount)
    }

    var isValid: Bool {
        resultTimeoutSeconds >= 1 && (sensors.map { TimerLaneMapping(sensors: $0) != nil } ?? true)
            && (profile?.validate().isEmpty ?? true)
    }

    static func decode(_ json: String?) throws -> TimerSettings {
        guard let json else { return TimerSettings() }
        guard let settings = try? JSONDecoder().decode(TimerSettings.self, from: Data(json.utf8)),
            settings.isValid
        else { throw EngineError.invalidTimerSettings }
        return settings
    }

    func encoded() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return String(decoding: (try? encoder.encode(self)) ?? Data(), as: UTF8.self)
    }
}
