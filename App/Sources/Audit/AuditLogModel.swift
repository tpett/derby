import DerbyStore
import Observation

@MainActor
@Observable
final class AuditLogModel {
    enum State: Equatable { case idle, loading, loaded, failed }

    private(set) var groups: [AuditGroup] = []
    private(set) var state: State = .idle

    @ObservationIgnored private let provider: any AuditEntryProviding
    @ObservationIgnored private let formatting: AuditFormatting

    init(provider: any AuditEntryProviding, formatting: AuditFormatting = .standard()) {
        self.provider = provider
        self.formatting = formatting
    }

    func load() async {
        state = .loading
        do {
            let entries = try await provider.auditEntries()
            let formatting = formatting
            groups = await Task.detached { AuditLog.groups(from: entries, formatting: formatting) }.value
            state = .loaded
        } catch {
            state = .failed
        }
    }
}
