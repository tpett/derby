import Foundation

struct FrameInterpreter: Sendable {
    static let maximumPendingLanes = 64

    private var pending: [LaneResult] = []
    private var poisoned = false
    private let usesPartialResults: Bool

    init(usesPartialResults: Bool) { self.usesPartialResults = usesPartialResults }

    mutating func apply(_ outcome: FrameOutcome, frame: [UInt8]) -> (
        event: ParserEvent?, diagnostics: [ParserDiagnostic]
    ) {
        switch outcome {
        case .model(let name): return (.model(name), [])
        case .gate:
            clear()
            return (.gateOpened, [])
        case .result(let lanes): return (.result(lanes), [])
        case .part(let lanes): return (nil, accumulate(lanes))
        case .end:
            defer { clear() }
            guard !poisoned else {
                return (nil, [Self.diagnostic("A result was dropped because one of its lines could not be read.")])
            }
            return (pending.isEmpty ? nil : .result(pending), [])
        case .failed(let failure):
            poisoned = poisoned || usesPartialResults
            return (
                nil,
                [
                    Self.diagnostic(
                        "Could not read `\(Self.excerpt(frame))`: \(failure.message) (column \(failure.column))")
                ]
            )
        case .ignored, .unmatched: return (nil, [])
        }
    }

    mutating func apply(_ item: ProfileFramer.Item, compiled: CompiledTimerProfile)
        -> (event: ParserEvent?, diagnostics: [ParserDiagnostic])
    {
        switch item {
        case .frame(let frame): return apply(compiled.evaluate(frame: frame), frame: frame)
        case .overflow:
            poisoned = poisoned || usesPartialResults
            return (nil, [Self.diagnostic("A line longer than \(ProfileFramer.maximumFrameLength) bytes was dropped.")])
        }
    }

    mutating func clear() {
        pending.removeAll()
        poisoned = false
    }

    private mutating func accumulate(_ lanes: [LaneResult]) -> [ParserDiagnostic] {
        guard !poisoned else { return [] }
        if let repeated = lanes.first(where: { lane in pending.contains { $0.lane == lane.lane } }) {
            poisoned = true
            return [Self.diagnostic("Lane \(repeated.lane) appeared twice in one result.")]
        }
        guard pending.count + lanes.count <= Self.maximumPendingLanes else {
            poisoned = true
            return [Self.diagnostic("A result can hold at most \(Self.maximumPendingLanes) lanes.")]
        }
        pending += lanes
        return []
    }

    private static func diagnostic(_ message: String) -> ParserDiagnostic { ParserDiagnostic(message: message) }

    private static func excerpt(_ frame: [UInt8]) -> String {
        let shown = ByteEscapes.encode(frame.prefix(60))
        return frame.count > 60 ? shown + "…" : shown
    }
}

public struct ProfileTimerParser: TimerParser {
    public let compiled: CompiledTimerProfile
    private var framer: ProfileFramer
    private var interpreter: FrameInterpreter
    private var diagnostics: [ParserDiagnostic] = []

    public static let maximumDiagnostics = 4

    public init(profile: TimerProfile) throws {
        try self.init(compiled: profile.compiled())
    }

    public init(compiled: CompiledTimerProfile) throws {
        self.compiled = compiled
        framer = try ProfileFramer(framing: compiled.profile.framing)
        interpreter = FrameInterpreter(usesPartialResults: compiled.usesPartialResults)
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

    public mutating func takeDiagnostics() -> [ParserDiagnostic] {
        defer { diagnostics.removeAll() }
        return diagnostics
    }

    public mutating func consume(_ bytes: Data) -> [ParserEvent] {
        var events: [ParserEvent] = []
        for item in framer.appendItems(bytes) {
            let applied = interpreter.apply(item, compiled: compiled)
            if let event = applied.event { events.append(event) }
            diagnostics += applied.diagnostics.prefix(max(Self.maximumDiagnostics - diagnostics.count, 0))
        }
        return events
    }
}
