public enum SchedulingEligibility: Hashable, Sendable {
    case eligible
    /// Schedulable only because the operator overrode; the caller logs the override.
    case overridden
    case ineligible

    public var isSchedulable: Bool { self != .ineligible }
}

extension Entry {
    public func schedulingEligibility(weightLimit: Weight) -> SchedulingEligibility {
        if isWithdrawn || isRemoved { return .ineligible }
        let meetsRule =
            switch `class` {
            case .official: isReady(weightLimit: weightLimit)
            case .open: checkedIn
            }
        if meetsRule { return .eligible }
        return overrideReady ? .overridden : .ineligible
    }

    public func isSchedulable(weightLimit: Weight) -> Bool {
        schedulingEligibility(weightLimit: weightLimit).isSchedulable
    }
}
