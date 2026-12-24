import DerbyCore
import DerbyEngine
import Foundation
import Observation

@MainActor
@Observable
final class RaceControlModel {
    struct Message: Equatable {
        var text: String
        var isError: Bool
    }

    let engine: RaceEngine
    var message: Message?
    private(set) var confirmingRerun: Int?
    private(set) var focusLane: Int?
    private(set) var isBusy = false

    var swapHeat: Int?
    var swapSelection: [Int] = []
    var pendingSwap: LaneEditProposal?
    var makeUpNeeds: [MakeUpPrompt] = []
    var prompts: [RunPromptRow] = []
    var editingHeat: Int?
    var expandedHeats: Set<Int> = []
    var editDrafts: [Int: LaneDraft] = [:]

    private var drafts: [Int: LaneDraft] = [:]
    private var draftHeat: Int?
    private var noResultDismissed: Int?
    private var savedHeat: Int?
    private var seenTimerResult: String?
    var lastAccepted: Int?
    var dismissedPrompts: Set<RunPromptRow.ID> = []
    var judgeSlots: [String: [EntryID: JudgeSlot]] = [:]
    var promptProposals: [RunPromptRow.ID: RunPromptProposal] = [:]

    static let arming = "Wait for the timer to finish arming."

    init(engine: RaceEngine) {
        self.engine = engine
        adoptSavedDraft()
        refreshPrompts()
    }

    var timerIndicator: TimerIndicator { TimerIndicator.make(engine.timerState.connection) }

    var backupLine: BackupStatusLine { BackupStatusLine.make(engine.backupStatus) }

    var snapshot: EngineSnapshot { engine.snapshot }
    var laneCount: Int { snapshot.settings.laneCount }

    var current: ScheduledHeat? {
        snapshot.schedule.heats.filter { $0.status.isActive }
            .min { ($0.sequence, $0.id) < ($1.sequence, $1.id) }
    }

    var next: ScheduledHeat? {
        snapshot.schedule.heats.filter { $0.status == .queued }
            .min { ($0.sequence, $0.id) < ($1.sequence, $1.id) }
    }

    var isScheduleBuilt: Bool { snapshot.schedule.seed != nil }

    func name(of heat: ScheduledHeat) -> HeatName {
        HeatNaming.name(of: Self.sceneHeat(heat), in: snapshot.schedule.heats.map(Self.sceneHeat))
    }

    private static func sceneHeat(_ heat: ScheduledHeat) -> SceneHeat {
        SceneHeat(
            id: heat.id, stage: heat.stage, kind: heat.kind, sequence: heat.sequence,
            status: heat.status, lanes: heat.lanes)
    }

    var entriesByID: [EntryID: Entry] {
        Dictionary(snapshot.roster.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private var pendingRuns: [RunSnapshot] {
        guard let current else { return [] }
        let own = snapshot.runs.filter { $0.heatID == current.id && !$0.isAccepted }
        guard let latest = own.map(\.attempt).max() else { return [] }
        return own.filter { $0.attempt == latest }
    }

    var hasPendingResult: Bool { !pendingRuns.isEmpty }

    private var activeDrafts: [Int: LaneDraft] { draftHeat == current?.id ? drafts : [:] }

    var lanes: [RaceControlLane] {
        guard let current else { return [] }
        var pending: [Int: LaneDraft] = [:]
        for run in pendingRuns where current.lanes.indices.contains(run.lane - 1) {
            guard current.lanes[run.lane - 1] == run.entry else { continue }
            pending[run.lane] = LaneDraft(
                time: run.timeUs.map(LaneTimeText.text(microseconds:)) ?? "", outcome: run.outcome)
        }
        return RaceControlLanes.rows(
            lineup: current.lanes, laneCount: laneCount, entries: entriesByID, pending: pending,
            drafts: activeDrafts)
    }

    var nextLanes: [RaceControlLane] {
        guard let next else { return [] }
        return RaceControlLanes.rows(
            lineup: next.lanes, laneCount: laneCount, entries: entriesByID, pending: [:], drafts: [:])
    }

    func setTime(lane: Int, _ text: String) {
        edit(lane: lane) { $0.time = text }
        syncPending()
    }

    func setOutcome(lane: Int, _ outcome: LaneOutcome) {
        edit(lane: lane) {
            $0.outcome = outcome
            if outcome != .finished { $0.time = "" }
        }
        syncPending()
    }

    private func edit(lane: Int, _ change: (inout LaneDraft) -> Void) {
        guard let current, let row = lanes.first(where: { $0.lane == lane }), row.isEditable
        else { return }
        if draftHeat != current.id {
            drafts = [:]
            draftHeat = current.id
        }
        var draft = drafts[lane] ?? LaneDraft(time: row.time, outcome: row.outcome)
        change(&draft)
        drafts[lane] = draft
    }

    func clearDrafts() {
        drafts = [:]
        draftHeat = nil
        focusLane = nil
        savedHeat = nil
    }

    func rekeyDrafts(heat: Int, swapping a: Int, _ b: Int) {
        guard draftHeat == heat else { return }
        let first = drafts[a]
        drafts[a] = drafts[b]
        drafts[b] = first
    }

    func releaseSavedResult() throws {
        guard let current, savedHeat == current.id else { return }
        savedHeat = nil
        if hasPendingResult { try engine.discardDraft(heat: current.id) }
    }

    private func adoptSavedDraft() {
        guard let current, current.status == .staged, !pendingRuns.isEmpty,
            pendingRuns.allSatisfy({ $0.source == .manual })
        else { return }
        savedHeat = current.id
        draftHeat = current.id
        for row in lanes where row.isEditable {
            drafts[row.lane] = LaneDraft(time: row.time, outcome: row.outcome)
        }
    }

    func reconcileTimerResult() {
        guard let current, current.status == .armed || current.status == .running,
            let first = pendingRuns.first, first.source == .timer
        else { return }
        let key = "\(current.id)-\(first.attempt)"
        guard seenTimerResult != key else { return }
        seenTimerResult = key
        guard draftHeat == current.id, !drafts.isEmpty else { return }
        clearDrafts()
        succeed("The timer's result replaced the times you typed.")
    }

    func syncPending() {
        guard let current, !isBusy else { return }
        guard current.status == .staged else {
            refreshPrompts()
            return
        }
        let rows = lanes
        let unfinished = rows.contains {
            $0.isEditable && ($0.outcome == .jumpedRail || $0.outcome == .disabled)
        }
        do {
            if unfinished, !activeDrafts.isEmpty, RaceControlLanes.acceptBlocker(rows) == nil {
                for row in rows where row.isEditable {
                    drafts[row.lane] = LaneDraft(time: row.time, outcome: row.outcome)
                }
                try engine.saveTypedResult(heat: current.id, typed: RaceControlLanes.typed(rows))
                savedHeat = current.id
            } else {
                try releaseSavedResult()
            }
        } catch {
            fail(error)
            return
        }
        refreshPrompts()
    }

    var timerLink: RaceControlBanner.TimerLink {
        switch engine.timerState.connection {
        case .detached: .detached
        case .connected: .connected
        case .disconnected: .disconnected
        }
    }

    private var noResultPrompt: Bool {
        guard let current else { return false }
        return engine.timerState.noResultHeat == Int64(current.id)
            && noResultDismissed != current.id
    }

    var banner: RaceControlBanner {
        RaceControlBanner.make(
            RaceControlBanner.Input(
                heat: current?.status, heatName: current.map { name(of: $0).title },
                nextName: next.map { name(of: $0).title }, isScheduleBuilt: isScheduleBuilt,
                hasPendingResult: hasPendingResult,
                isComplete: current != nil && lanesBlocker == nil, timer: timerLink,
                noResultPrompt: noResultPrompt))
    }

    var stageLabel: String {
        guard let next else { return "Stage next heat" }
        let base = "Stage " + Self.lowerFirst(name(of: next).title)
        if snapshot.settings.stageAndArm, timerLink == .connected { return base + " & arm gate" }
        return base
    }

    var stageBlocker: String? {
        if let current {
            return "Accept or re-run \(Self.lowerFirst(name(of: current).title)) first."
        }
        if next == nil { return isScheduleBuilt ? "No heat is waiting." : "Build the schedule first." }
        return nil
    }

    func stageNext() async {
        if let blocker = stageBlocker {
            fail(blocker)
            return
        }
        guard let next, !isBusy else { return }
        isBusy = true
        clearDrafts()
        noResultDismissed = nil
        do {
            let outcome = try await engine.stageHeat(next.id)
            if case .stagedArmFailed(let error) = outcome {
                fail("Staged, but the gate was not armed. " + Self.text(of: error))
            } else {
                message = nil
            }
        } catch {
            fail(error)
        }
        isBusy = false
        syncPending()
    }

    var armBlocker: String? {
        if isBusy { return Self.arming }
        guard let current else { return "Stage a heat first." }
        guard current.status == .staged else { return "Only a staged heat can be armed." }
        switch timerLink {
        case .detached: return "Connect a timer to arm the gate. You can still type the times."
        case .disconnected: return "The timer is disconnected. It reconnects on its own."
        case .connected: break
        }
        let waiting = hasPendingResult && savedHeat != current.id
        return waiting ? "Discard or accept the saved result before arming." : nil
    }

    func arm() async {
        if let blocker = armBlocker {
            fail(blocker)
            return
        }
        guard let current, !isBusy else { return }
        isBusy = true
        do {
            try releaseSavedResult()
            try await engine.arm(heat: current.id)
            message = nil
        } catch {
            fail(error)
        }
        isBusy = false
        syncPending()
    }

    var disarmBlocker: String? {
        guard let current else { return "No heat is armed." }
        if isBusy { return Self.arming }
        return current.status == .armed ? nil : "Only an armed heat can be disarmed."
    }

    func disarm() {
        run(disarmBlocker) { heat in try engine.disarm(heat: heat) }
    }

    var unstageBlocker: String? {
        guard let current else { return "No heat is staged." }
        if isBusy { return Self.arming }
        switch current.status {
        case .staged: return nil
        case .armed: return "Disarm the heat before unstaging it."
        default: return "Re-run the heat to bring it back to staged."
        }
    }

    func unstage() {
        run(unstageBlocker) { heat in
            try releaseSavedResult()
            try engine.unstage(heat: heat)
            clearDrafts()
        }
    }

    private func run(_ blocker: String?, _ body: (Int) throws -> Void) {
        if let blocker {
            fail(blocker)
            return
        }
        guard let current else { return }
        do {
            try body(current.id)
            message = nil
        } catch {
            fail(error)
        }
    }

    private var lanesBlocker: String? {
        guard current != nil else { return "No heat is staged, armed or running." }
        return RaceControlLanes.acceptBlocker(lanes)
    }

    var acceptBlocker: String? {
        if current != nil, isBusy { return Self.arming }
        return lanesBlocker
    }

    func accept() {
        reconcileTimerResult()
        if let blocker = acceptBlocker {
            fail(blocker)
            return
        }
        guard let current else { return }
        do {
            if activeDrafts.isEmpty, hasPendingResult {
                try engine.acceptPending(heat: current.id)
            } else {
                try engine.accept(heat: current.id, typed: RaceControlLanes.typed(lanes))
            }
            lastAccepted = current.id
            clearDrafts()
            message = Message(
                text: "\(name(of: current).title) accepted.", isError: false)
            refreshPrompts()
        } catch {
            fail(error)
        }
    }

    var rerunTarget: ScheduledHeat? {
        current
            ?? completed.lazy.filter { $0.status == .done }.first.flatMap { row in
                snapshot.schedule.heats.first { $0.id == row.id }
            }
    }

    var rerunBlocker: String? {
        guard let target = rerunTarget else { return "No heat to re-run yet." }
        if isBusy, target.status.isActive { return Self.arming }
        if target.status == .staged, !hasPendingResult {
            return "Nothing to re-run yet: the heat has no result."
        }
        return nil
    }

    func rerunCurrent() {
        if let blocker = rerunBlocker {
            fail(blocker)
            return
        }
        if let target = rerunTarget { rerun(heat: target.id) }
    }

    func rerun(heat id: Int) {
        guard let heat = snapshot.schedule.heats.first(where: { $0.id == id }) else {
            fail("That heat no longer exists.")
            return
        }
        if heat.status == .done {
            confirmingRerun = id
            message = nil
            return
        }
        perform(rerunning: id)
    }

    func confirmRerun() {
        guard let id = confirmingRerun else { return }
        confirmingRerun = nil
        perform(rerunning: id)
    }

    func cancelRerun() { confirmingRerun = nil }

    private func perform(rerunning id: Int) {
        do {
            switch try engine.rerunHeat(id) {
            case .aborted: message = Message(text: "The heat is back to staged.", isError: false)
            case .discardedPending:
                message = Message(text: "The saved result was discarded.", isError: false)
            case .newHeat:
                message = Message(
                    text: "A one-off re-run was added. Stage it from Up next.", isError: false)
            }
            clearDrafts()
        } catch {
            fail(error)
        }
    }

    var forceEndBlocker: String? {
        if timerLink == .detached { return "No timer is connected." }
        if !engine.timerState.supportsForceEnd { return "This timer cannot end a heat early." }
        return current?.status == .running ? nil : "Force end works on a running heat."
    }

    func forceEnd() async {
        if let blocker = forceEndBlocker {
            fail(blocker)
            return
        }
        do {
            try await engine.forceEndTimer()
            message = nil
        } catch {
            fail(error)
        }
    }

    func keepWaiting() {
        noResultDismissed = nil
        engine.keepWaitingForResult()
    }

    var enterByHandBlocker: String? { current == nil ? "No heat is staged." : nil }

    func enterByHand() {
        guard let current else { return }
        noResultDismissed = current.id
        focusLane = lanes.first(where: \.isEditable)?.lane
    }

    func fail(_ text: String) { message = Message(text: text, isError: true) }

    func fail(_ error: Error) {
        fail(
            (error as? EngineError).map(Self.text(of:))
                ?? "Something went wrong: \(error.localizedDescription)")
    }

    static func text(of error: EngineError) -> String {
        SettingsMessages.message(for: error, levelName: nil)
    }

    func succeed(_ text: String) { message = Message(text: text, isError: false) }

    static func lowerFirst(_ text: String) -> String {
        text.prefix(1).lowercased() + text.dropFirst()
    }
}
