public protocol TimerAdapter: Sendable {
    var events: AsyncStream<TimerEvent> { get }
    /// Race Control disables "Force end" when this is false.
    var supportsForceEnd: Bool { get }
    func connect() async throws
    func disconnect() async
    /// Lanes that hold a car. Callers invoke `reset()` first.
    func arm(lanes: Set<Int>) async throws
    func reset() async throws
    /// No-op if unsupported.
    func forceEnd() async throws
}
