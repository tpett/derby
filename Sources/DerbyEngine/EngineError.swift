import DerbyCore

/// Why a command was refused. A refused command writes nothing and leaves the snapshot as it was.
public enum EngineError: Error, Equatable, Sendable {
    case titleTooLong(length: Int)
    case troopLineTooLong(length: Int)
    case welcomeTimeTooLong(length: Int)
    case logoUnreadable
    case logoNotPNG
    case logoCorrupt
    case logoTooLarge(bytes: Int)
    case logoDimensionsTooLarge(width: Int, height: Int)
    case invalidSetting(SettingsField)
    /// No backup folder is set in Event Settings.
    case backupNotConfigured
    /// The backup folder is the event folder or inside it, so a backup would sit in what it protects.
    case backupInsideEvent
    case settingLockedAfterRacing(SettingsField)
    case openClassHasCars(count: Int)
    case levelHasCars(LevelID, count: Int)
    case levelNotFound(LevelID)
    /// The stored settings changed since the proposal was made; ask for approval again.
    case staleProposal
    case entryNotFound(EntryID)
    case entryRemoved(EntryID)
    case racerNameRequired
    case invalidCarNumber(Int)
    case duplicateCarNumber(Int)
    case levelRequired
    case levelDisabled(LevelID)
    case openClassDisabled
    case invalidWeight
    case overrideReasonRequired
    case timerNotAttached
    /// The timer was detached or replaced while the command was waiting on it.
    case timerSessionEnded
    case timerCommandFailed(String)
    case invalidTimerSettings
    case heatNotFound(Int64)
    case heatNotArmable(HeatStatus)
    case testRunBlocked(heat: Int64)
    case noRunningHeat
    case forceEndUnavailable
    case judgeNameRequired
    case judgeNotFound(JudgeID)
    /// The award is hidden, merged away, or has no eligible car.
    case awardNotFound(AwardKey)
    case entryNotEligibleForAward(EntryID, AwardKey)
    /// The judges' votes already pick a winner, so no ruling or direct winner is recorded.
    case awardAlreadyDecided(AwardKey, winner: EntryID)
    case photoUnreadable
    case photoTooSmall
    case photoFileTooLarge(bytes: Int)
    case photoTooManyPixels
    case carNumberCannotBeCleared
    case scheduleLocked
    case noSchedulableCars
    case scheduleNotBuilt
    case heatNotQueued(heatID: Int, status: HeatStatus)
    case heatInProgress(heatID: Int)
    case wrongLaneCount(expected: Int, got: Int)
    case emptyHeat
    case duplicateCarInHeat(EntryID)
    case entryWithdrawn(EntryID)
    case entryNotSchedulable(EntryID)
    /// The heat machine refused the step; nothing was written.
    case heatRefused(HeatWarning)
    /// Discard or accept the heat's pending result before arming it.
    case pendingResultExists(heat: Int)
    /// The saved result came from the timer, so it is discarded as an attempt, not as a draft.
    case pendingResultNotADraft(heat: Int)
    case invalidLaneResult(lane: Int, LaneResultFault)
    /// The lineup or sensor mapping changed while the timer was arming, so the arming no longer matches.
    case armingSuperseded(heat: Int64)
    case correctionRefused(CorrectionError)
    /// The heat has no accepted run in that lane.
    case runNotFound(heat: Int, lane: Int)
    /// The lane already holds a run or a car in that heat.
    case laneOccupied(heat: Int, lane: Int)
    /// The tie changed, or no longer needs a run-off, since it was listed.
    case runOffTieNotCurrent
    /// A run-off for these cars is still waiting on its heats.
    case runOffAlreadyBuilt(heatIDs: [Int])
    case runOffPlanRefused(RunOffPlanError)
    case championDisabled
    /// No level has a car with a finished run, so there is nobody to race.
    case championHasNoFinalists
    case rehearsalNeedsEmptyEvent
    case rehearsalNeedsEveryLevel
}

public enum LaneResultFault: Equatable, Sendable {
    case invalidTime
    case missingTime
    case timeWithUnfinishedOutcome
    case noCarInLane
    case unknownLane
    case duplicateLane
    /// The saved result is for a different car than the lane now holds.
    case stalePendingResult
}
