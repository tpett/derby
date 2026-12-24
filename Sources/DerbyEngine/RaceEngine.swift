import DerbyCore
import DerbyStore
import Foundation
import Observation

@MainActor @Observable
public final class RaceEngine {
    public nonisolated static let defaultTitle = "Worthy Derby"

    public let store: EventStore
    /// Hand this value, not the engine, to the public window.
    public private(set) var snapshot: EngineSnapshot

    @ObservationIgnored let clock: @Sendable () -> Timestamp
    @ObservationIgnored var logoFiles = LogoFileOperations.live

    public init(
        store: EventStore,
        clock: @escaping @Sendable () -> Timestamp = RaceEngine.systemClock
    ) throws {
        self.store = store
        self.clock = clock
        self.snapshot = try EngineSnapshot.load(from: store)
    }

    public nonisolated static func systemClock() -> Timestamp {
        Timestamp(Date())!
    }

    public func reload() throws {
        let loaded = try EngineSnapshot.load(from: store)
        if loaded != snapshot { snapshot = loaded }
    }

    /// Runs `body` as one transaction stamped with `command` and the engine clock, then reloads.
    /// Throwing from `body` rolls everything back and leaves the snapshot untouched.
    @discardableResult
    func execute<Result: Sendable>(
        _ command: String, _ body: @Sendable (AuditTransaction) throws -> Result
    ) throws -> Result {
        let result = try store.perform(command, at: clock(), body)
        try reload()
        return result
    }
}
