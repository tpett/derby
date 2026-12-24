public enum StatusChip: Hashable, Sendable, CaseIterable {
    case notHere
    case needsWeighIn
    case overLimit
    case needsInspection
    case failedInspection
    case ready
    case withdrawn
    case removed

    public var label: String {
        switch self {
        case .notHere: "Not here"
        case .needsWeighIn: "Needs weigh-in"
        case .overLimit: "Over limit"
        case .needsInspection: "Needs inspection"
        case .failedInspection: "Failed inspection"
        case .ready: "Ready"
        case .withdrawn: "Withdrawn"
        case .removed: "Removed"
        }
    }
}

extension Entry {
    public var isWithdrawn: Bool { withdrawnAt != nil }
    public var isRemoved: Bool { removedAt != nil }

    /// The first applicable chip wins: removed, withdrawn, not here, weight, then inspection.
    public func statusChip(weightLimit: Weight) -> StatusChip {
        if isRemoved { return .removed }
        if isWithdrawn { return .withdrawn }
        if !checkedIn { return .notHere }
        guard let weight else { return .needsWeighIn }
        if !weight.isWithin(limit: weightLimit) { return .overLimit }
        switch inspection {
        case .none: return .needsInspection
        case .failed: return .failedInspection
        case .passed: return .ready
        }
    }

    public func isReady(weightLimit: Weight) -> Bool {
        statusChip(weightLimit: weightLimit) == .ready
    }
}
