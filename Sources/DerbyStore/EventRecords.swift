import DerbyCore
import GRDB

public struct EventRecord: Hashable, Sendable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "event"

    public var title: String
    public var troopLine: String?
    public var logoFile: String?
    public var date: Timestamp?
    public var checkinTime: Timestamp?
    public var racingTime: Timestamp?
    public var awardsTime: Timestamp?
    /// Plain text shown on the Welcome scene, so "after lunch" is allowed.
    public var welcomeCheckin: String?
    public var welcomeRacing: String?
    public var welcomeAwards: String?

    public init(
        title: String, troopLine: String? = nil, logoFile: String? = nil, date: Timestamp? = nil,
        checkinTime: Timestamp? = nil, racingTime: Timestamp? = nil, awardsTime: Timestamp? = nil,
        welcomeCheckin: String? = nil, welcomeRacing: String? = nil, welcomeAwards: String? = nil
    ) {
        self.welcomeCheckin = welcomeCheckin
        self.welcomeRacing = welcomeRacing
        self.welcomeAwards = welcomeAwards
        self.title = title
        self.troopLine = troopLine
        self.logoFile = logoFile
        self.date = date
        self.checkinTime = checkinTime
        self.racingTime = racingTime
        self.awardsTime = awardsTime
    }

    public init(row: Row) {
        title = row["title"]
        troopLine = row["troop_line"]
        logoFile = row["logo_file"]
        date = row["date"]
        checkinTime = row["checkin_time"]
        racingTime = row["racing_time"]
        awardsTime = row["awards_time"]
        welcomeCheckin = row["welcome_checkin"]
        welcomeRacing = row["welcome_racing"]
        welcomeAwards = row["welcome_awards"]
    }

    public func encode(to container: inout PersistenceContainer) {
        container["id"] = 1
        container["title"] = title
        container["troop_line"] = troopLine
        container["logo_file"] = logoFile
        container["date"] = date
        container["checkin_time"] = checkinTime
        container["racing_time"] = racingTime
        container["awards_time"] = awardsTime
        container["welcome_checkin"] = welcomeCheckin
        container["welcome_racing"] = welcomeRacing
        container["welcome_awards"] = welcomeAwards
    }
}

public struct SettingsRecord: Hashable, Sendable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "settings"

    public var settings: Settings
    /// Opaque JSON owned by the timer slice.
    public var timerSettings: String?
    /// Opaque JSON owned by the display slice.
    public var displaySettings: String?

    public init(settings: Settings, timerSettings: String? = nil, displaySettings: String? = nil) {
        self.settings = settings
        self.timerSettings = timerSettings
        self.displaySettings = displaySettings
    }

    public init(row: Row) throws {
        var s = Settings()
        s.laneCount = row["lane_count"]
        s.grouping = try row.rawEnum("grouping")
        s.dropSlowest = row["drop_slowest"]
        s.weightLimit = Weight(hundredths: row["weight_limit"])
        s.awardsPerLevel = row["awards_per_level"]
        s.mergeBodyTypes = row["merge_body_types"]
        s.mergeLevels = row["merge_levels"]
        s.openClassEnabled = row["open_class_enabled"]
        s.championEnabled = row["champion_enabled"]
        s.finalistsPerLevel = row["finalists_per_level"]
        s.showPhotos = row["show_photos"]
        s.standingsTopN = row["standings_top_n"]
        s.stageAndArm = row["stage_and_arm"]
        s.autoShowResult = row["auto_show_result"]
        s.resultSeconds = row["result_seconds"]
        s.standingsSeconds = row["standings_seconds"]
        s.backupFolder = row["backup_folder"]
        s.cameraDevice = row["camera_device"]
        settings = s
        timerSettings = row["timer_settings"]
        displaySettings = row["display_settings"]
    }

    public func encode(to container: inout PersistenceContainer) {
        container["id"] = 1
        container["lane_count"] = settings.laneCount
        container["grouping"] = settings.grouping.rawValue
        container["drop_slowest"] = settings.dropSlowest
        container["weight_limit"] = settings.weightLimit.hundredths
        container["awards_per_level"] = settings.awardsPerLevel
        container["merge_body_types"] = settings.mergeBodyTypes
        container["merge_levels"] = settings.mergeLevels
        container["open_class_enabled"] = settings.openClassEnabled
        container["champion_enabled"] = settings.championEnabled
        container["finalists_per_level"] = settings.finalistsPerLevel
        container["show_photos"] = settings.showPhotos
        container["standings_top_n"] = settings.standingsTopN
        container["stage_and_arm"] = settings.stageAndArm
        container["auto_show_result"] = settings.autoShowResult
        container["result_seconds"] = settings.resultSeconds
        container["standings_seconds"] = settings.standingsSeconds
        container["backup_folder"] = settings.backupFolder
        container["camera_device"] = settings.cameraDevice
        container["timer_settings"] = timerSettings
        container["display_settings"] = displaySettings
    }
}

public struct DisplayStateRecord: Hashable, Sendable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "display_state"

    public var scene: String
    public var sceneParameters: String?
    public var manualHold: Bool

    public init(scene: String, sceneParameters: String? = nil, manualHold: Bool = false) {
        self.scene = scene
        self.sceneParameters = sceneParameters
        self.manualHold = manualHold
    }

    public init(row: Row) {
        scene = row["scene"]
        sceneParameters = row["scene_parameters"]
        manualHold = row["manual_hold"]
    }

    public func encode(to container: inout PersistenceContainer) {
        container["id"] = 1
        container["scene"] = scene
        container["scene_parameters"] = sceneParameters
        container["manual_hold"] = manualHold
    }
}
