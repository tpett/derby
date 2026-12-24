import DerbyCore

/// A settings column; the raw value is the name written to audit rows.
public enum SettingsField: String, Sendable, Hashable, CaseIterable {
    case laneCount = "lane_count"
    case grouping
    case dropSlowest = "drop_slowest"
    case weightLimit = "weight_limit"
    case awardsPerLevel = "awards_per_level"
    case mergeBodyTypes = "merge_body_types"
    case mergeLevels = "merge_levels"
    case openClassEnabled = "open_class_enabled"
    case championEnabled = "champion_enabled"
    case finalistsPerLevel = "finalists_per_level"
    case showPhotos = "show_photos"
    case standingsTopN = "standings_top_n"
    case stageAndArm = "stage_and_arm"
    case autoShowResult = "auto_show_result"
    case resultSeconds = "result_seconds"
    case standingsSeconds = "standings_seconds"
    case backupFolder = "backup_folder"
    case cameraDevice = "camera_device"

    static let scoring: Set<SettingsField> = [
        .dropSlowest, .weightLimit, .awardsPerLevel, .mergeBodyTypes, .mergeLevels,
        .openClassEnabled,
    ]

    static let lockedAfterRacing: Set<SettingsField> = [.laneCount, .grouping]
}

extension Settings {
    func text(of field: SettingsField) -> String? {
        func flag(_ value: Bool) -> String { value ? "1" : "0" }
        switch field {
        case .laneCount: return String(laneCount)
        case .grouping: return grouping.rawValue
        case .dropSlowest: return flag(dropSlowest)
        case .weightLimit: return String(weightLimit.hundredths)
        case .awardsPerLevel: return String(awardsPerLevel)
        case .mergeBodyTypes: return flag(mergeBodyTypes)
        case .mergeLevels: return flag(mergeLevels)
        case .openClassEnabled: return flag(openClassEnabled)
        case .championEnabled: return flag(championEnabled)
        case .finalistsPerLevel: return String(finalistsPerLevel)
        case .showPhotos: return flag(showPhotos)
        case .standingsTopN: return standingsTopN.map(String.init)
        case .stageAndArm: return flag(stageAndArm)
        case .autoShowResult: return flag(autoShowResult)
        case .resultSeconds: return String(resultSeconds)
        case .standingsSeconds: return String(standingsSeconds)
        case .backupFolder: return backupFolder
        case .cameraDevice: return cameraDevice
        }
    }

    func changedFields(from old: Settings) -> [SettingsField] {
        SettingsField.allCases.filter { text(of: $0) != old.text(of: $0) }
    }

    /// Seconds are range-checked only when the edit changes them, so a stored legacy value never blocks other edits.
    func firstInvalidField(changingFrom old: Settings) -> SettingsField? {
        if !(2...4).contains(laneCount) { return .laneCount }
        if weightLimit.hundredths < 0 { return .weightLimit }
        if !(1...3).contains(awardsPerLevel) { return .awardsPerLevel }
        if !(1...3).contains(finalistsPerLevel) { return .finalistsPerLevel }
        if let top = standingsTopN, top < 1 { return .standingsTopN }
        if resultSeconds != old.resultSeconds, !Settings.sceneSecondsRange.contains(resultSeconds) {
            return .resultSeconds
        }
        if standingsSeconds != old.standingsSeconds, !Settings.sceneSecondsRange.contains(standingsSeconds) {
            return .standingsSeconds
        }
        return nil
    }
}
