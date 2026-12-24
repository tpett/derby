import DerbyStore

public struct WelcomeTimes: Sendable, Equatable {
    public var checkin: String?
    public var racing: String?
    public var awards: String?

    public init(checkin: String? = nil, racing: String? = nil, awards: String? = nil) {
        self.checkin = checkin
        self.racing = racing
        self.awards = awards
    }
}

extension RaceEngine {
    public nonisolated static let maxWelcomeTimeLength = 40

    /// Blank text is stored as no text. Only changed fields write audit rows.
    public func setWelcomeTimes(_ times: WelcomeTimes) throws {
        func normalized(_ text: String?) -> String? {
            let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return trimmed.isEmpty ? nil : trimmed
        }
        let next = WelcomeTimes(
            checkin: normalized(times.checkin), racing: normalized(times.racing),
            awards: normalized(times.awards))
        for text in [next.checkin, next.racing, next.awards] {
            if let text, text.count > Self.maxWelcomeTimeLength {
                throw EngineError.welcomeTimeTooLong(length: text.count)
            }
        }
        try execute("set-welcome-times") { tx in
            let event = try tx.eventRecord()
            var updated = event
            updated.welcomeCheckin = next.checkin
            updated.welcomeRacing = next.racing
            updated.welcomeAwards = next.awards
            var changes: [FieldChange] = []
            if event.welcomeCheckin != next.checkin {
                changes.append(
                    FieldChange(field: "welcome_checkin", old: event.welcomeCheckin, new: next.checkin))
            }
            if event.welcomeRacing != next.racing {
                changes.append(
                    FieldChange(field: "welcome_racing", old: event.welcomeRacing, new: next.racing))
            }
            if event.welcomeAwards != next.awards {
                changes.append(
                    FieldChange(field: "welcome_awards", old: event.welcomeAwards, new: next.awards))
            }
            guard !changes.isEmpty else { return }
            try tx.update(updated, changes: changes, reason: nil)
        }
    }
}
