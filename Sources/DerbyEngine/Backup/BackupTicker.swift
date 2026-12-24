import Foundation

/// The repeating timer behind the interval backup. Tests drive a fake; the app uses `ClockBackupTicker`.
@MainActor
public protocol BackupTicker: AnyObject {
    func start(every microseconds: Int64, _ tick: @escaping @MainActor () -> Void)
    func stop()
}

@MainActor
public final class ClockBackupTicker: BackupTicker {
    private var task: Task<Void, Never>?

    public init() {}

    public func start(every microseconds: Int64, _ tick: @escaping @MainActor () -> Void) {
        task?.cancel()
        task = Task { @MainActor in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .microseconds(microseconds)) } catch { return }
                tick()
            }
        }
    }

    public func stop() {
        task?.cancel()
        task = nil
    }
}
