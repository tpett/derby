import DerbyCore
import DerbyEngine
import Foundation
import Observation

@MainActor
@Observable
final class RosterModel: ExitGuardedModel {
    struct Message: Equatable {
        var text: String
        var isError: Bool
    }

    enum Focus: Equatable {
        case number, name, carName, weight
    }

    enum MoveToOpenOffer: Equatable {
        case available
        case unavailable(String)
    }

    enum OverrideOffer: Equatable {
        case mark
        case clear
        case unavailable(String)
    }

    enum PendingChange: Equatable {
        case newRacer
        case edit(EntryID, focus: Focus?)
        case leave
    }

    let engine: RaceEngine
    private(set) var pendingChange: PendingChange?
    private var leaveCompletion: ((Bool) -> Void)?
    var draft: RosterDraft {
        didSet { releaseCapturedPhotoIfReplaced() }
    }
    var filter = RosterFilter()
    var focusRequest: Focus?
    private(set) var message: Message?
    private(set) var busyReason: String?
    private let storePhoto: @MainActor (EntryID, URL) async throws -> Void
    private let capturedPhoto = CapturedPhotoFile()

    init(
        engine: RaceEngine,
        setPhoto: (@MainActor (EntryID, URL) async throws -> Void)? = nil
    ) {
        self.engine = engine
        storePhoto = setPhoto ?? { id, url in try await engine.setPhoto(id, from: url) }
        draft = RosterDraft(defaultLevel: Self.defaultLevel(in: engine.snapshot))
    }

    private var snapshot: EngineSnapshot { engine.snapshot }
    var weightLimit: Weight { snapshot.settings.weightLimit }
    var levels: [Level] { snapshot.levels }

    var tiles: RosterTiles { RosterTiles(roster: snapshot.roster, weightLimit: weightLimit) }

    var rows: [RosterRow] {
        RosterListing.rows(
            roster: snapshot.roster, levels: levels, weightLimit: weightLimit, filter: filter)
    }

    var levelChoices: [Level] {
        levels.filter { $0.enabled || $0.id == draft.levelID }
    }

    var classChoices: [RacerClass] {
        snapshot.settings.openClassEnabled || draft.racerClass == .open
            ? [.official, .open] : [.official]
    }

    var draftChip: StatusChip { draft.chip(weightLimit: weightLimit) }
    var saveBlocker: String? { busyReason ?? draft.problem?.reason }

    var photoURL: URL? {
        draft.pendingPhoto ?? draft.entryID.flatMap { snapshot.photoURLs[$0] }
    }

    private var loadedEntry: Entry? {
        draft.entryID.flatMap { id in snapshot.roster.first { $0.id == id } }
    }

    var hasLoadedCar: Bool { loadedEntry.map { !$0.isRemoved } ?? false }
    var isLoadedCarWithdrawn: Bool { loadedEntry?.isWithdrawn ?? false }
    var canWithdraw: Bool { hasLoadedCar && !isLoadedCarWithdrawn }

    var moveToOpenOffer: MoveToOpenOffer? {
        guard draft.inspection == .failed, draft.racerClass == .official else { return nil }
        return snapshot.settings.openClassEnabled
            ? .available : .unavailable("The Open class is turned off in Event Settings.")
    }

    var overrideOffer: OverrideOffer {
        guard let entry = loadedEntry, !entry.isRemoved else {
            return .unavailable("Load a racer first.")
        }
        if draft != RosterDraft(entry: entry) {
            return .unavailable("Save changes before overriding.")
        }
        if entry.overrideReady { return .clear }
        if entry.isWithdrawn { return .unavailable("Reinstate this car first.") }
        if entry.schedulingEligibility(weightLimit: weightLimit) == .eligible {
            return .unavailable("This car already meets the check-in rules.")
        }
        return .mark
    }

    var assignNumbersBlocker: String? {
        snapshot.roster.contains { $0.carNumber == nil && !$0.isRemoved }
            ? nil : "Every car already has a number."
    }

    var isDirty: Bool { draft != cleanDraft }

    var canSaveBeforeLeaving: Bool { busyReason == nil && draft.problem == nil }

    private var cleanDraft: RosterDraft {
        if let entry = loadedEntry, !entry.isRemoved { return RosterDraft(entry: entry) }
        return RosterDraft(defaultLevel: Self.defaultLevel(in: snapshot))
    }

    func newRacer() {
        guard busyReason == nil else { return }
        request(.newRacer, dirty: isDirty)
    }

    func edit(_ id: EntryID, focus: Focus? = nil) {
        guard busyReason == nil else { return }
        guard snapshot.roster.contains(where: { $0.id == id && !$0.isRemoved }) else {
            message = Message(text: "That car is no longer in the roster.", isError: true)
            return
        }
        request(.edit(id, focus: focus), dirty: isDirty)
    }

    func submitCarNumber() {
        guard busyReason == nil, case .number(let number) = draft.number,
            let match = snapshot.roster.first(where: {
                $0.carNumber == number && !$0.isRemoved && $0.id != draft.entryID
            })
        else { return }
        var typed = draft
        typed.carNumber = cleanDraft.carNumber
        request(.edit(match.id, focus: nil), dirty: typed != cleanDraft)
    }

    func requestExit(_ completion: @escaping (Bool) -> Void) {
        finishLeave(false)
        guard isDirty else { return completion(true) }
        leaveCompletion = completion
        pendingChange = .leave
    }

    @discardableResult
    func saveAndContinue() -> Task<Void, Never>? {
        guard let change = pendingChange, canSaveBeforeLeaving else { return nil }
        pendingChange = nil
        busyReason = Self.savingReason
        return Task { [weak self] in
            guard let self else { return }
            let saved = await commitAndReset()
            busyReason = nil
            guard saved else { return finishLeave(false, for: change) }
            perform(change)
        }
    }

    func discardAndContinue() {
        guard let change = pendingChange else { return }
        pendingChange = nil
        discardCapturedPhoto()
        if change == .leave { draft = cleanDraft }
        perform(change)
    }

    func cancelPendingChange() {
        guard pendingChange != nil else { return }
        finishLeave(false)
        pendingChange = nil
    }

    private func request(_ change: PendingChange, dirty: Bool) {
        finishLeave(false)
        if dirty { pendingChange = change } else { perform(change) }
    }

    private func perform(_ change: PendingChange) {
        switch change {
        case .newRacer: resetDraft()
        case .edit(let id, let focus): load(id, focus: focus)
        case .leave: finishLeave(true, for: change)
        }
    }

    private func finishLeave(_ proceed: Bool, for change: PendingChange = .leave) {
        guard change == .leave, let completion = leaveCompletion else { return }
        leaveCompletion = nil
        completion(proceed)
    }

    private func load(_ id: EntryID, focus: Focus?) {
        guard let entry = snapshot.roster.first(where: { $0.id == id }), !entry.isRemoved else {
            message = Message(text: "That car is no longer in the roster.", isError: true)
            return
        }
        draft = RosterDraft(entry: entry)
        message = nil
        focusRequest = focus
    }

    func perform(_ action: RosterRowAction, on id: EntryID) {
        guard busyReason == nil else { return }
        switch action {
        case .checkIn: run { try engine.setCheckedIn(id, true) }
        case .weigh: edit(id, focus: .weight)
        case .edit: edit(id)
        }
    }

    @discardableResult
    func save() async -> Bool {
        guard busyReason == nil else { return false }
        busyReason = Self.savingReason
        defer { busyReason = nil }
        return await commitAndReset()
    }

    private static let savingReason = "Saving the racer…"

    private func commitAndReset() async -> Bool {
        guard let id = await commit(moveToOpen: false) else { return false }
        if draft.entryID == id { resetDraft() }
        message = Message(text: "Saved.", isError: false)
        return true
    }

    func moveToOpen() async {
        guard busyReason == nil else { return }
        if case .unavailable(let reason) = moveToOpenOffer {
            message = Message(text: reason, isError: true)
            return
        }
        busyReason = "Saving the racer…"
        defer { busyReason = nil }
        guard let id = await commit(moveToOpen: true) else { return }
        if draft.entryID == id, let entry = loadedEntry { draft = RosterDraft(entry: entry) }
        message = Message(text: "Moved to the Open class.", isError: false)
    }

    func withdraw() {
        guard busyReason == nil, let id = draft.entryID else { return }
        run {
            try engine.withdraw(id)
        } success: {
            "Withdrawn."
        }
    }

    func reinstate() {
        guard busyReason == nil, let id = draft.entryID else { return }
        run {
            try engine.reinstate(id)
        } success: {
            "Reinstated."
        }
    }

    func remove(reason: String?) {
        guard busyReason == nil, let id = draft.entryID else { return }
        run {
            try engine.remove(id, reason: reason)
        } success: {
            self.resetDraft()
            return "Removed."
        }
    }

    func setOverrideReady(_ enabled: Bool, reason: String) {
        guard busyReason == nil, let id = draft.entryID else { return }
        if case .unavailable(let reason) = overrideOffer {
            message = Message(text: reason, isError: true)
            return
        }
        run {
            try engine.setOverrideReady(id, enabled, reason: reason)
        } success: {
            enabled ? "Marked ready by override." : "Override cleared."
        }
    }

    func assignNumbers() {
        guard busyReason == nil else { return }
        var count = 0
        run {
            count = try engine.assignNumbers().count
        } success: {
            "Numbered \(count) \(count == 1 ? "car" : "cars")."
        }
    }

    /// False when the photo was not taken up; `message` then says why.
    @discardableResult
    func attachPhoto(from url: URL) async -> Bool {
        guard busyReason == nil else { return false }
        guard let id = draft.entryID else {
            draft.pendingPhoto = url
            message = nil
            return true
        }
        busyReason = "Saving the photo…"
        defer { busyReason = nil }
        do {
            try await storePhoto(id, url)
            message = Message(text: "Photo saved.", isError: false)
            return true
        } catch is CancellationError {
            return false
        } catch {
            message = errorMessage(error)
            return false
        }
    }

    /// Like `attachPhoto`, for a file the caller deletes afterwards. An unsaved racer keeps a copy
    /// until the photo is saved or the form moves on.
    @discardableResult
    func attachCapture(from url: URL) async -> Bool {
        guard draft.entryID == nil else { return await attachPhoto(from: url) }
        guard busyReason == nil else { return false }
        let copy = FileManager.default.temporaryDirectory
            .appendingPathComponent("derby-pending-\(UUID().uuidString).\(url.pathExtension)")
        do {
            try FileManager.default.copyItem(at: url, to: copy)
        } catch {
            message = Message(text: "The photo could not be kept: \(error.localizedDescription)", isError: true)
            return false
        }
        capturedPhoto.adopt(copy)
        draft.pendingPhoto = copy
        message = nil
        return true
    }

    /// What the camera sheet shows when the photo was not taken up; nil when it was.
    func attachFromCamera(_ url: URL) async -> String? {
        await attachCapture(from: url) ? nil : message?.text ?? "The photo was not saved."
    }

    func discardCapturedPhoto() {
        if let copy = capturedPhoto.url, draft.pendingPhoto == copy { draft.pendingPhoto = nil }
        capturedPhoto.remove()
    }

    private func releaseCapturedPhotoIfReplaced() {
        guard let copy = capturedPhoto.url, draft.pendingPhoto != copy else { return }
        capturedPhoto.remove()
    }

    private func resetDraft() {
        draft = RosterDraft(defaultLevel: Self.defaultLevel(in: snapshot))
        message = nil
        focusRequest = .number
    }

    private func commit(moveToOpen: Bool) async -> EntryID? {
        if let problem = draft.problem {
            message = Message(text: problem.reason, isError: true)
            return nil
        }
        let id: EntryID
        do {
            id = try writeCar(moveToOpen: moveToOpen)
        } catch {
            message = errorMessage(error)
            return nil
        }
        guard let photo = draft.pendingPhoto else { return id }
        let ownedCopy = capturedPhoto.url == photo ? capturedPhoto.release() : nil
        draft.pendingPhoto = nil
        defer { ownedCopy.map { try? FileManager.default.removeItem(at: $0) } }
        do {
            try await storePhoto(id, photo)
        } catch {
            message = Message(
                text: "Saved, but the photo failed: \(errorMessage(error).text)", isError: true)
            return nil
        }
        return id
    }

    private func writeCar(moveToOpen: Bool) throws -> EntryID {
        let details = EntryDetails(
            racerName: draft.racerName, carName: draft.carName, levelID: draft.levelID,
            class: draft.racerClass, bodyType: draft.bodyType)
        var number: Int?
        if case .number(let value) = draft.number { number = value }
        let id = try engine.saveCheckIn(
            draft.entryID,
            CheckInSave(
                details: details, carNumber: number, weight: draft.weightValue,
                inspection: draft.inspection, moveToOpen: moveToOpen))
        draft.entryID = id
        return id
    }

    private func run(_ body: () throws -> Void, success: (() -> String)? = nil) {
        do {
            try body()
            message = success.map { Message(text: $0(), isError: false) }
        } catch {
            message = errorMessage(error)
        }
    }

    private func errorMessage(_ error: Error) -> Message {
        guard let error = error as? EngineError else {
            return Message(text: "Something went wrong: \(error.localizedDescription)", isError: true)
        }
        let levelName = draft.levelID.flatMap { id in levels.first { $0.id == id }?.name }
        return Message(
            text: SettingsMessages.message(for: error, levelName: levelName), isError: true)
    }

    private static func defaultLevel(in snapshot: EngineSnapshot) -> LevelID? {
        snapshot.levels.first(where: \.enabled)?.id
    }
}
