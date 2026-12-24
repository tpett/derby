public enum RacerClass: String, Hashable, Sendable, CaseIterable {
    case official
    case open
}

public enum BodyType: String, Hashable, Sendable, CaseIterable {
    case wood
    case printed
}

public enum Inspection: String, Hashable, Sendable, CaseIterable {
    case none
    case passed
    case failed
}

public enum Grouping: String, Hashable, Sendable, CaseIterable {
    case separate
    case mixed
}
