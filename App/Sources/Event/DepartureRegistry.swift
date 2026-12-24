import SwiftUI

@MainActor
final class DepartureRegistry {
    private struct Entry {
        let token: ExitRegistration
        weak var model: (any ExitGuardedModel)?
    }

    private var entries: [Entry] = []
    private var approving = false

    @discardableResult
    func register(_ model: any ExitGuardedModel) -> ExitRegistration {
        let token = ExitRegistration()
        entries.append(Entry(token: token, model: model))
        return token
    }

    func unregister(_ token: ExitRegistration) {
        entries.removeAll { $0.token == token }
    }

    private var live: [any ExitGuardedModel] {
        entries.removeAll { $0.model == nil }
        return entries.compactMap(\.model)
    }

    var isDirty: Bool { live.contains(where: \.isDirty) }

    var blocksReplacement: Bool { !approving && isDirty }

    func requestDeparture(_ proceed: @escaping () -> Void) {
        ExitDecisions.resolve(live) { [weak self] allowed in
            guard allowed else { return }
            self?.approving = true
            proceed()
            self?.approving = false
        }
    }
}

private struct DepartureRegistryKey: EnvironmentKey {
    static let defaultValue: DepartureRegistry? = nil
}

extension EnvironmentValues {
    var departureRegistry: DepartureRegistry? {
        get { self[DepartureRegistryKey.self] }
        set { self[DepartureRegistryKey.self] = newValue }
    }
}
