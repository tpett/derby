import Foundation

/// Turns frame outcomes into parser events, gathering partial-result lines until the end line.
struct FrameInterpreter: Sendable {
    static let maximumPendingLanes = 64

    private var pending: [LaneResult] = []

    mutating func apply(_ outcome: FrameOutcome) -> ParserEvent? {
        switch outcome {
        case .model(let name): return .model(name)
        case .gate:
            pending.removeAll()
            return .gateOpened
        case .result(let lanes): return .result(lanes)
        case .part(let lanes):
            pending += lanes.prefix(Self.maximumPendingLanes - pending.count)
            return nil
        case .end:
            defer { pending.removeAll() }
            return pending.isEmpty ? nil : .result(pending)
        case .ignored, .unmatched, .failed: return nil
        }
    }

    mutating func clear() { pending.removeAll() }
}

public struct ProfileTimerParser: TimerParser {
    public let compiled: CompiledTimerProfile
    private var framer: ProfileFramer
    private var interpreter = FrameInterpreter()

    public init(profile: TimerProfile) throws {
        try self.init(compiled: profile.compiled())
    }

    public init(compiled: CompiledTimerProfile) throws {
        self.compiled = compiled
        framer = try ProfileFramer(framing: compiled.profile.framing)
    }

    public var resetCommand: Data? { compiled.resetCommand }
    public var forceEndCommand: Data? { compiled.forceEndCommand }
    public var connectCommand: Data? { compiled.connectCommand }
    public var bufferedByteCount: Int { framer.pendingCount }

    public func armCommand(lanes: Set<Int>) -> Data? { compiled.armCommand(sensors: lanes) }

    public mutating func discardPartialInput() {
        framer.clear()
        interpreter.clear()
    }

    public mutating func consume(_ bytes: Data) -> [ParserEvent] {
        framer.append(bytes).compactMap { interpreter.apply(compiled.evaluate(frame: $0)) }
    }
}
