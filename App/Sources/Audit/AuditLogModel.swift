import DerbyStore
import Observation

@MainActor
@Observable
final class AuditLogModel {
    enum State: Equatable { case idle, loading, loaded, failed }

    private(set) var groups: [AuditGroup] = []
    private(set) var state: State = .idle

    var showsRefreshFailure: Bool { state == .failed && !groups.isEmpty }

    @ObservationIgnored private let provider: any AuditEntryProviding
    @ObservationIgnored private let formatting: AuditFormatting
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var settledState: State = .idle
    @ObservationIgnored private var inflight: Task<[AuditGroup], Error>?

    init(provider: any AuditEntryProviding, formatting: AuditFormatting = .standard()) {
        self.provider = provider
        self.formatting = formatting
    }

    func load() async {
        generation += 1
        let mine = generation
        inflight?.cancel()
        let provider = provider
        let formatting = formatting
        let task = Task.detached {
            let entries = try await provider.auditEntries()
            try Task.checkCancellation()
            return AuditLog.groups(from: entries, formatting: formatting)
        }
        inflight = task
        state = .loading
        let result = await withTaskCancellationHandler {
            await task.result
        } onCancel: {
            task.cancel()
        }
        guard mine == generation else { return }
        inflight = nil
        if Task.isCancelled {
            state = settledState
            return
        }
        switch result {
        case .success(let loaded):
            groups = loaded
            settledState = .loaded
        case .failure(let error):
            if error is CancellationError {
                state = settledState
                return
            }
            settledState = .failed
        }
        state = settledState
    }
}
