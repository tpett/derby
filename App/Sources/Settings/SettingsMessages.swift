import DerbyCore
import DerbyEngine
import DerbyStore

enum SettingsFieldID: Hashable {
    case title, troopLine, logo
    case welcomeCheckin, welcomeRacing, welcomeAwards
    case resultTimeout
    case setting(SettingsField)
    case level(LevelID)
}

enum SettingsMessages {
    static let lockedAfterRacing = "Locked once the first heat is accepted."
    static let weightFormat = "Enter a weight such as 5.00."
    static let oneToThree = "Enter 1, 2 or 3."
    static let sceneSeconds =
        "Enter a whole number of seconds from \(Settings.sceneSecondsRange.lowerBound) to \(Settings.sceneSecondsRange.upperBound)."
    static let positiveWhole = "Enter a whole number of 1 or more."
    static let timeoutSeconds = "Enter a whole number of seconds, 1 or more."
    static let fullPath = "Enter a full path, such as /Volumes/Backup."

    static func message(for error: EngineError, levelName: String?) -> String {
        switch error {
        case .titleTooLong: "Use \(RaceEngine.maxTitleLength) characters or fewer."
        case .troopLineTooLong: "Use \(RaceEngine.maxTroopLineLength) characters or fewer."
        case .welcomeTimeTooLong: "Use \(RaceEngine.maxWelcomeTimeLength) characters or fewer."
        case .logoUnreadable: "The logo file could not be read."
        case .logoNotPNG: "The logo must be a PNG file."
        case .logoCorrupt: "That PNG is damaged and could not be read."
        case .logoTooLarge: "The logo file is over 10 MB."
        case .logoDimensionsTooLarge(let width, let height):
            "The logo is \(width)×\(height) pixels. The limit is 4096×4096."
        case .invalidSetting(let field): invalid(field)
        case .backupNotConfigured: "Choose a backup folder first."
        case .backupInsideEvent:
            "The backup folder is inside the event folder, so losing the event would lose the backups. Choose another folder."
        case .settingLockedAfterRacing: lockedAfterRacing
        case .openClassHasCars(let count):
            "The Open class has \(cars(count)). Remove \(count == 1 ? "it" : "them")"
                + " before turning it off."
        case .levelHasCars(_, let count):
            "\(levelName ?? "This level") has \(cars(count)). Move or remove"
                + " \(count == 1 ? "it" : "them") before turning the level off."
        case .levelNotFound: "That level no longer exists."
        case .staleProposal: "This change was based on out-of-date information. Review it and try again."
        case .entryNotFound, .entryRemoved: "That car is no longer in the roster."
        case .racerNameRequired: "Enter the racer's name."
        case .invalidCarNumber, .duplicateCarNumber: "Choose a car number that no other car uses."
        case .levelRequired: "Choose a level."
        case .levelDisabled: "That level is turned off."
        case .openClassDisabled: "The Open class is turned off."
        case .invalidWeight: "Enter a weight such as 5.00."
        case .overrideReasonRequired: "Enter a reason for the override."
        case .timerNotAttached: "No timer is connected."
        case .timerSessionEnded: "The timer was disconnected."
        case .timerCommandFailed: "The timer did not respond."
        case .invalidTimerSettings: "The timer settings are not valid."
        case .heatNotFound: "That heat no longer exists."
        case .heatNotArmable: "Only a staged heat can be armed."
        case .testRunBlocked: "Finish or abort the current heat before a test run."
        case .noRunningHeat: "No heat is running."
        case .forceEndUnavailable: "This timer cannot be force ended."
        case .judgeNameRequired: "Enter the judge's name."
        case .judgeNotFound: "That judge is no longer on the panel."
        case .awardNotFound: "That award is no longer offered."
        case .awardAlreadyDecided: "The judges' votes already decided this award."
        case .entryNotEligibleForAward: "That car is not in this award's group."
        case .photoUnreadable: "That file could not be read as a photo."
        case .photoTooSmall: "That photo is too small. Use one at least 4×3 pixels."
        case .photoFileTooLarge: "That photo file is over 50 MB. Use a smaller file."
        case .photoTooManyPixels: "That photo is over 64 million pixels. Use a smaller image."
        case .carNumberCannotBeCleared:
            "A car's number cannot be removed. Enter another number or keep this one."
        case .scheduleLocked: "Locked once the first heat is accepted."
        case .noSchedulableCars: "No car is ready to race yet."
        case .scheduleNotBuilt: "Build the schedule first."
        case .heatNotQueued: "Only a queued heat can be changed."
        case .heatInProgress: "Finish or unstage the heat in progress first."
        case .wrongLaneCount(let expected, _): "Fill \(expected) lanes, leaving any empty."
        case .emptyHeat: "Put at least one car in the heat."
        case .duplicateCarInHeat: "A car can only race once in a heat."
        case .entryWithdrawn: "That car is withdrawn."
        case .entryNotSchedulable: "That car is not ready to be scheduled."
        case .heatRefused(let warning): heatMessage(warning)
        case .pendingResultExists: "Accept or discard the saved result before arming."
        case .pendingResultNotADraft: "The saved result came from the timer. Discard it as a re-run."
        case .invalidLaneResult(let lane, let fault): laneMessage(lane, fault)
        case .armingSuperseded: "The lineup changed while arming. Arm the heat again."
        case .correctionRefused(let error): correctionMessage(error)
        case .laneOccupied(_, let lane): "Lane \(lane) is already taken in this heat."
        case .runNotFound(_, let lane): "Lane \(lane) has no accepted result in this heat."
        case .runOffTieNotCurrent: "That tie changed. Check the standings and build the run-off again."
        case .runOffAlreadyBuilt: "A run-off for these cars is already waiting to be raced."
        case .runOffPlanRefused:
            "Those lanes do not fit this run-off. Put every tied car in a lane of the track, once."
        case .championDisabled: "The champion race is turned off in Event Settings."
        case .championHasNoFinalists: "No car has finished a run yet, so there is nobody to race."
        case .rehearsalNeedsEmptyEvent: "The rehearsal kit only fills an event that has no cars."
        case .rehearsalNeedsEveryLevel: "The rehearsal kit needs all five program levels turned on."
        }
    }

    static func correctionMessage(_ error: CorrectionError) -> String {
        switch error {
        case .notRerunnable: "Only a heat that has raced, or is in play, can be re-run."
        case .noResultToReview: "This heat has no result to review."
        case .emptyLineup: "The heat has no cars to re-run."
        case .swapNotAllowed: "Lanes can only be swapped before a heat is armed or after it is done."
        case .carNotInHeat: "That car did not race in this heat."
        case .noCarInLane(let lane): "Lane \(lane) has no car."
        case .invalidLanes: "Choose two different lanes of the track."
        }
    }

    static func heatMessage(_ warning: HeatWarning) -> String {
        switch warning {
        case .unknownHeat: "That heat no longer exists."
        case .illegalTransition: "The heat is not in a state where that can be done."
        case .anotherHeatInProgress: "Another heat is armed or running."
        case .noPendingResult: "The heat has no saved result."
        case .resultDiscardedBeforeArmed: "A result arrived before the heat was armed."
        case .resultIgnoredNotArmed: "A result arrived for a heat that is not armed."
        case .gateIgnoredNotArmed: "The gate opened while no heat was armed."
        case .duplicateResultKeptFirst: "A second result arrived; the first was kept."
        }
    }

    static func laneMessage(_ lane: Int, _ fault: LaneResultFault) -> String {
        switch fault {
        case .invalidTime: "Lane \(lane): enter a time such as 3.1234."
        case .missingTime: "Lane \(lane): enter a time or mark the car unfinished."
        case .timeWithUnfinishedOutcome: "Lane \(lane): an unfinished car has no time."
        case .noCarInLane: "Lane \(lane) has no car. Clear its time."
        case .unknownLane, .duplicateLane: "Lane \(lane) is not part of this heat."
        case .stalePendingResult: "Lane \(lane): the saved result is for a different car."
        }
    }

    static func invalid(_ field: SettingsField) -> String {
        switch field {
        case .weightLimit: weightFormat
        case .awardsPerLevel, .finalistsPerLevel: oneToThree
        case .backupFolder: fullPath
        case .resultSeconds, .standingsSeconds: sceneSeconds
        default: positiveWhole
        }
    }

    static func backupWarning(_ warning: BackupWarning) -> String {
        switch warning {
        case .synced:
            "This folder may be synced to the cloud. Pick a folder that is not synced."
        case .sameDiskAsEvent:
            "This folder is on the same disk as this event. One disk failure would lose both."
        case .destinationOnInternalDisk:
            "This folder is on the laptop's own disk. If the laptop fails, the backups go with it."
        }
    }

    static func lines(for proposal: ScoringProposal) -> [String] {
        proposal.changes.map { change in
            let render = { (value: String?) in text(of: change.field, value) }
            return "\(label(of: change.field)): \(render(change.old)) → \(render(change.new))"
        }
    }

    static func label(of field: SettingsField) -> String {
        switch field {
        case .laneCount: "Lanes"
        case .grouping: "Heat grouping"
        case .dropSlowest: "Drop each car's slowest run"
        case .weightLimit: "Weight limit"
        case .awardsPerLevel: "Awards per level"
        case .mergeBodyTypes: "Merge body types"
        case .mergeLevels: "Merge levels"
        case .openClassEnabled: "Allow an Open class"
        case .championEnabled: "Run a champion race"
        case .finalistsPerLevel: "Finalists per level"
        case .showPhotos: "Show photos"
        case .standingsTopN: "Top N only"
        case .stageAndArm: "Stage and arm in one step"
        case .autoShowResult: "Show results automatically"
        case .resultSeconds: "Result seconds"
        case .standingsSeconds: "Standings seconds"
        case .backupFolder: "Backup folder"
        case .cameraDevice: "Camera"
        }
    }

    private static func text(of field: SettingsField, _ value: String?) -> String {
        guard let value else { return "none" }
        switch field {
        case .weightLimit:
            return Int(value).map { Weight(hundredths: $0).text + " oz" } ?? value
        case .dropSlowest, .mergeBodyTypes, .mergeLevels, .openClassEnabled, .championEnabled,
            .showPhotos, .stageAndArm, .autoShowResult:
            return value == "1" ? "on" : "off"
        default:
            return value
        }
    }

    private static func cars(_ count: Int) -> String { count == 1 ? "1 car" : "\(count) cars" }
}
