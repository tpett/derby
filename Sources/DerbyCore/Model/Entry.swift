import Foundation

public struct Entry: Hashable, Sendable {
    public var id: EntryID
    public var racerName: String
    public var carName: String
    /// A label only; rows refer to entries by `id`. Nil until assigned; positive and unique after.
    public var carNumber: Int?
    /// `nil` only for Open cars.
    public var levelID: LevelID?
    public var `class`: RacerClass
    public var bodyType: BodyType
    public var checkedIn: Bool
    public var weight: Weight?
    public var inspection: Inspection
    public var overrideReady: Bool
    public var withdrawnAt: Date?
    public var removedAt: Date?
    public var removedReason: String?

    public init(
        id: EntryID, racerName: String, carName: String, carNumber: Int?, levelID: LevelID?,
        class: RacerClass, bodyType: BodyType, checkedIn: Bool = false, weight: Weight? = nil,
        inspection: Inspection = .none, overrideReady: Bool = false, withdrawnAt: Date? = nil,
        removedAt: Date? = nil, removedReason: String? = nil
    ) {
        self.id = id
        self.racerName = racerName
        self.carName = carName
        self.carNumber = carNumber
        self.levelID = levelID
        self.class = `class`
        self.bodyType = bodyType
        self.checkedIn = checkedIn
        self.weight = weight
        self.inspection = inspection
        self.overrideReady = overrideReady
        self.withdrawnAt = withdrawnAt
        self.removedAt = removedAt
        self.removedReason = removedReason
    }
}
