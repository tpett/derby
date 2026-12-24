import Foundation

public struct FrameFailure: Hashable, Sendable, Error {
    public let column: Int
    public let message: String

    public init(column: Int, message: String) {
        self.column = column
        self.message = message
    }
}

public enum FrameOutcome: Hashable, Sendable {
    case model(String)
    case gate
    case result([LaneResult])
    case part([LaneResult])
    case end
    case ignored
    case unmatched
    case failed(FrameFailure)
}

/// A validated profile with its templates and escapes decoded once.
public struct CompiledTimerProfile: Sendable {
    public let profile: TimerProfile

    private struct Rule: Sendable {
        let kind: LineRule.Kind
        let lead: [UInt8]
        let exact: Bool
        let matcher: ResultMatcher?
    }

    private let rules: [Rule]
    let resetCommand: Data?
    let forceEndCommand: Data?
    let connectCommand: Data?
    private let arm: ArmPlan?
    let usesPartialResults: Bool

    init(profile: TimerProfile) throws {
        self.profile = profile
        rules = try profile.rules.map { rule in
            let template = rule.kind.readsResults ? rule.result : nil
            let matcher = try template.map { template in
                ResultMatcher(
                    entry: try ParsedTemplate(parsing: template.entry).elements,
                    separator: try ParsedTemplate(parsing: template.separator).elements,
                    laneLabels: template.laneLabels, placeStyle: template.placeStyle, decimals: template.timeDecimals,
                    unit: profile.timeUnit, placeFromOrder: template.placeFromOrder, laneMap: profile.laneMap,
                    noTimeAtOrAbove: profile.noTimeAtOrAbove)
            }
            return Rule(kind: rule.kind, lead: try ByteEscapes.decode(rule.lead), exact: rule.exact, matcher: matcher)
        }
        usesPartialResults = profile.rules.contains { $0.kind == .resultPart }
        resetCommand = try profile.commands.reset.map { Data(try ByteEscapes.decode($0)) }
        forceEndCommand = try profile.commands.forceEnd.map { Data(try ByteEscapes.decode($0)) }
        connectCommand = try profile.commands.connect.map { Data(try ByteEscapes.decode($0)) }
        arm = try profile.commands.arm.flatMap { try ArmPlan(arm: $0, laneMap: profile.laneMap) }
    }

    public func armCommand(sensors: Set<Int>) -> Data? { arm?.command(sensors: sensors) }

    public func evaluate(frame: [UInt8]) -> FrameOutcome {
        var failure: FrameFailure?
        for rule in rules where leads(rule, frame) {
            switch rule.kind {
            case .ignore: return .ignored
            case .gate: return .gate
            case .resultEnd: return .end
            case .model:
                let name = Self.text(frame[rule.lead.count...]).trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { return .model(name) }
            case .result, .resultPart:
                guard let matcher = rule.matcher else { continue }
                switch matcher.match(frame, from: rule.lead.count) {
                case .success(let lanes): return rule.kind == .result ? .result(lanes) : .part(lanes)
                case .failure(let found): failure = failure ?? found
                }
            }
        }
        return failure.map(FrameOutcome.failed) ?? .unmatched
    }

    private func leads(_ rule: Rule, _ frame: [UInt8]) -> Bool {
        guard frame.starts(with: rule.lead) else { return false }
        guard rule.exact else { return true }
        return frame[rule.lead.count...].allSatisfy(ResultMatcher.isSpace)
    }

    private static func text(_ bytes: ArraySlice<UInt8>) -> String {
        String(String.UnicodeScalarView(bytes.map { Unicode.Scalar($0) }))
    }
}

struct ArmPlan: Sendable {
    private enum Piece: Sendable {
        case bytes([UInt8])
        case lane, letter, lowerLetter
    }

    private let clear: [UInt8]?
    private let mask: [Piece]?
    private let count: Int
    private let finally: [UInt8]?
    private let laneMap: LaneMap

    init?(arm: ArmCommands, laneMap: LaneMap) throws {
        clear = try arm.clearMasks.map(ByteEscapes.decode)
        finally = try arm.finally.map(ByteEscapes.decode)
        mask = try arm.maskLane.map { text in
            try TemplatePiece.split(text).map { piece in
                switch piece {
                case .text(let literal): .bytes(try ByteEscapes.decode(literal))
                case .token("lane"): .lane
                case .token("letter"): .letter
                default: .lowerLetter
                }
            }
        }
        count = arm.maskLaneCount
        self.laneMap = laneMap
        if clear == nil, mask == nil, finally == nil { return nil }
    }

    func command(sensors: Set<Int>) -> Data? {
        let occupied = Set(sensors.compactMap(laneMap.timerLane(forSensor:)))
        var bytes = clear ?? []
        if let mask {
            for lane in 1...count where !occupied.contains(lane) {
                for piece in mask {
                    switch piece {
                    case .bytes(let literal): bytes += literal
                    case .lane: bytes += Array(String(lane).utf8)
                    case .letter: bytes.append(UInt8(ascii: "A") + UInt8(lane - 1))
                    case .lowerLetter: bytes.append(UInt8(ascii: "a") + UInt8(lane - 1))
                    }
                }
            }
        }
        bytes += finally ?? []
        return Data(bytes)
    }
}
