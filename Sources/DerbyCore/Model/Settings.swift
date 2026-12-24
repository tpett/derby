public struct Settings: Hashable, Sendable {
    public var laneCount: Int = 4
    public var grouping: Grouping = .mixed
    public var dropSlowest: Bool = true
    public var weightLimit: Weight = Weight(hundredths: 500)
    public var awardsPerLevel: Int = 3
    public var mergeBodyTypes: Bool = false
    public var mergeLevels: Bool = false
    public var openClassEnabled: Bool = true
    public var championEnabled: Bool = true
    public var finalistsPerLevel: Int = 1
    public var showPhotos: Bool = true
    /// `nil` shows every car.
    public var standingsTopN: Int?
    public var stageAndArm: Bool = false
    public var autoShowResult: Bool = true
    public var resultSeconds: Int = 20
    public var standingsSeconds: Int = 15
    public var backupFolder: String?
    public var cameraDevice: String?

    /// Dwell time limits, in seconds, for the result and standings scenes.
    public static let sceneSecondsRange = 1...600

    public init() {}
}
