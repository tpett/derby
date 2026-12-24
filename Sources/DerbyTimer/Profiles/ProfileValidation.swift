import Foundation

public struct ProfileIssue: Hashable, Sendable {
    /// Dotted path into the profile, such as `rules[0].result.entry`.
    public let field: String
    public let message: String

    public init(field: String, message: String) {
        self.field = field
        self.message = message
    }
}

public struct ProfileValidationError: Error, Equatable, Sendable {
    public let issues: [ProfileIssue]

    public var message: String { issues.map(\.message).joined(separator: " ") }
}

extension TimerProfile {
    static let maximumMarkers = 8
    static let maximumMarkerBytes = 16
    public static let maximumNoTimeMicroseconds = 3_600_000_000

    public func validate() -> [ProfileIssue] {
        var issues: [ProfileIssue] = []
        func add(_ field: String, _ message: String) { issues.append(ProfileIssue(field: field, message: message)) }
        func escaped(_ field: String, _ text: String) {
            do { _ = try ByteEscapes.decode(text) } catch let error as ByteEscapeError {
                add(field, error.message)
            } catch {}
        }

        if version != Self.currentVersion {
            add("version", "This profile is version \(version); this app reads version \(Self.currentVersion).")
        }
        if name.trimmingCharacters(in: .whitespaces).isEmpty { add("name", "Give the profile a name.") }
        if id.range(of: #"^[a-z0-9]+(-[a-z0-9]+)*$"#, options: .regularExpression) == nil || id.count > 48 {
            add("id", "The id may use lowercase letters, digits and dashes only.")
        }
        if !(300...4_000_000).contains(serial.baudRate) {
            add("serial.baudRate", "Baud rate must be between 300 and 4,000,000.")
        }
        if !(5...8).contains(serial.dataBits) { add("serial.dataBits", "Data bits must be 5, 6, 7 or 8.") }
        if !(1...2).contains(serial.stopBits) { add("serial.stopBits", "Stop bits must be 1 or 2.") }
        validateFraming(add: add, escaped: escaped)
        if let noTimeAtOrAbove, noTimeAtOrAbove <= 0 { add("noTimeAtOrAbove", "The no-time limit must be above zero.") }
        if let noTimeAtOrAbove, noTimeAtOrAbove > Self.maximumNoTimeMicroseconds {
            add("noTimeAtOrAbove", "The no-time limit can be at most one hour.")
        }
        if !(-1000...1000).contains(laneMap.offset) {
            add("laneMap.offset", "Lane offset must be between -1000 and 1000.")
        }
        if !(1...16).contains(laneMap.laneCount) { add("laneMap.laneCount", "Lane count must be between 1 and 16.") }
        validateRules(add: add, escaped: escaped)
        escaped("commands.reset", commands.reset ?? "")
        escaped("commands.forceEnd", commands.forceEnd ?? "")
        escaped("commands.connect", commands.connect ?? "")
        if let arm = commands.arm { validateArm(arm, add: add, escaped: escaped) }
        return issues
    }

    public func compiled() throws -> CompiledTimerProfile {
        let issues = validate()
        guard issues.isEmpty else { throw ProfileValidationError(issues: issues) }
        do {
            return try CompiledTimerProfile(profile: self)
        } catch let error as TemplateError {
            throw ProfileValidationError(issues: [ProfileIssue(field: "rules", message: error.message)])
        } catch let error as ByteEscapeError {
            throw ProfileValidationError(issues: [ProfileIssue(field: "rules", message: error.message)])
        }
    }

    private func byteCount(_ text: String) -> Int { (try? ByteEscapes.decode(text))?.count ?? 0 }

    private func validateFraming(add: (String, String) -> Void, escaped: (String, String) -> Void) {
        switch framing.kind {
        case .delimited:
            if framing.terminators.isEmpty {
                add("framing.terminators", "Add at least one line terminator, such as \\r\\n.")
            }
            if framing.terminators.count > Self.maximumMarkers {
                add("framing.terminators", "Use at most \(Self.maximumMarkers) terminators.")
            }
            for terminator in framing.terminators {
                if terminator.isEmpty {
                    add("framing.terminators", "A terminator cannot be empty.")
                } else {
                    escaped("framing.terminators", terminator)
                    if byteCount(terminator) > Self.maximumMarkerBytes {
                        add("framing.terminators", "A terminator can be at most \(Self.maximumMarkerBytes) bytes.")
                    }
                }
            }
        case .fixedLength:
            if !(1...ProfileFramer.maximumFrameLength).contains(framing.length) {
                add("framing.length", "Frame length must be between 1 and \(ProfileFramer.maximumFrameLength).")
            }
        case .startEnd:
            if framing.start.isEmpty { add("framing.start", "Start bytes cannot be empty.") }
            if framing.end.isEmpty { add("framing.end", "End bytes cannot be empty.") }
            escaped("framing.start", framing.start)
            escaped("framing.end", framing.end)
            if byteCount(framing.start) > Self.maximumMarkerBytes {
                add("framing.start", "Start bytes can be at most \(Self.maximumMarkerBytes) bytes.")
            }
            if byteCount(framing.end) > Self.maximumMarkerBytes {
                add("framing.end", "End bytes can be at most \(Self.maximumMarkerBytes) bytes.")
            }
        }
    }

    private func validateRules(add: (String, String) -> Void, escaped: (String, String) -> Void) {
        if !rules.contains(where: { $0.kind.readsResults }) { add("rules", "Add a rule that reads results.") }
        for (index, rule) in rules.enumerated() {
            let path = "rules[\(index)]"
            escaped("\(path).lead", rule.lead)
            if rule.lead.isEmpty {
                switch rule.kind {
                case .gate: add("\(path).lead", "A gate rule needs the text the timer sends.")
                case .resultEnd: add("\(path).lead", "An end-of-results rule needs the text the timer sends.")
                case .ignore: add("\(path).lead", "An ignore rule needs the text to ignore.")
                case .result, .resultPart, .model: break
                }
            }
            guard rule.kind.readsResults else {
                if rule.result != nil { add("\(path).result", "Only result rules take an entry template.") }
                continue
            }
            guard let template = rule.result else {
                add("\(path).result", "A result rule needs an entry template.")
                continue
            }
            validate(template, path: "\(path).result", add: add)
        }
    }

    private func validate(_ template: ResultTemplate, path: String, add: (String, String) -> Void) {
        if let decimals = template.timeDecimals, !(0...6).contains(decimals) {
            add("\(path).timeDecimals", "Decimals must be between 0 and 6.")
        }
        do {
            let entry = try ParsedTemplate(parsing: template.entry)
            let lanes = entry.count { $0 == .lane }
            let times = entry.count { $0 == .time }
            let places = entry.count { if case .place = $0 { true } else { false } }
            if lanes == 0 { add("\(path).entry", "Add {lane} so the result knows which lane it belongs to.") }
            if lanes > 1 { add("\(path).entry", "{lane} can appear only once.") }
            if times == 0 { add("\(path).entry", "Add {time} so the result has a time.") }
            if times > 1 { add("\(path).entry", "{time} can appear only once.") }
            if places > 1 { add("\(path).entry", "{place} can appear only once.") }
            if places > 0, template.placeStyle == .numbers, template.timeDecimals == nil {
                add("\(path).timeDecimals", "Digit places run into the time; set how many decimals the time has.")
            }
        } catch let error as TemplateError {
            add("\(path).entry", error.message)
        } catch {}
        do {
            let separator = try ParsedTemplate(parsing: template.separator)
            let allowed = separator.elements.allSatisfy {
                switch $0 {
                case .literal, .whitespace: true
                default: false
                }
            }
            if !allowed { add("\(path).separator", "The separator can use only spaces, text and {ws}.") }
        } catch let error as TemplateError {
            add("\(path).separator", error.message)
        } catch {}
    }

    private func validateArm(_ arm: ArmCommands, add: (String, String) -> Void, escaped: (String, String) -> Void) {
        escaped("commands.arm.clearMasks", arm.clearMasks ?? "")
        escaped("commands.arm.finally", arm.finally ?? "")
        if !(1...16).contains(arm.maskLaneCount) {
            add("commands.arm.maskLaneCount", "Lane count must be between 1 and 16.")
        }
        guard let mask = arm.maskLane else { return }
        do {
            for piece in try TemplatePiece.split(mask) {
                switch piece {
                case .text(let text): escaped("commands.arm.maskLane", text)
                case .token(let name):
                    if !["lane", "letter", "lowerLetter"].contains(name) {
                        add("commands.arm.maskLane", "Unknown token {\(name)}. Use {lane}, {letter} or {lowerLetter}.")
                    }
                }
            }
        } catch let error as TemplateError {
            add("commands.arm.maskLane", error.message)
        } catch {}
    }
}
