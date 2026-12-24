import DerbyCore
import DerbyEngine
import Foundation
import Observation

@MainActor
@Observable
final class RosterModel {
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

    let engine: RaceEngine
    var draft: RosterDraft
    var filter = RosterFilter()
    var focusRequest: Focus?
    private(set) var message: Message?

    init(engine: RaceEngine) {
        self.engine = engine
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
    var saveBlocker: String? { draft.problem?.reason }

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

    var assignNumbersBlocker: String? {
        snapshot.roster.contains { $0.carNumber == nil && !$0.isRemoved }
            ? nil : "Every car already has a number."
    }

    func newRacer() {
        draft = RosterDraft(defaultLevel: Self.defaultLevel(in: snapshot))
        message = nil
        focusRequest = .number
    }

    func edit(_ id: EntryID) {
        guard let entry = snapshot.roster.first(where: { $0.id == id }), !entry.isRemoved else {
            message = Message(text: "That car is no longer in the roster.", isError: true)
            return
        }
        draft = RosterDraft(entry: entry)
        message = nil
    }

    /// Return in the car number field: an existing car's number loads that racer; any other
    /// number stays in the form for a new racer.
    func submitCarNumber() {
        guard case .number(let number) = draft.number,
            let match = snapshot.roster.first(where: {
                $0.carNumber == number && !$0.isRemoved && $0.id != draft.entryID
            })
        else { return }
        edit(match.id)
    }

    func perform(_ action: RosterRowAction, on id: EntryID) {
        switch action {
        case .checkIn: run { try engine.setCheckedIn(id, true) }
        case .weigh:
            edit(id)
            if draft.entryID == id { focusRequest = .weight }
        case .edit: edit(id)
        }
    }

    @discardableResult
    func save() async -> Bool {
        guard let id = await commit() else { return false }
        if draft.entryID == id { newRacer() }
        message = Message(text: "Saved.", isError: false)
        return true
    }

    func moveToOpen() async {
        if case .unavailable(let reason) = moveToOpenOffer {
            message = Message(text: reason, isError: true)
            return
        }
        guard let id = await commit() else { return }
        do {
            try engine.moveToOpen(id)
        } catch {
            message = errorMessage(error)
            return
        }
        if draft.entryID == id, let entry = loadedEntry { draft = RosterDraft(entry: entry) }
        message = Message(text: "Moved to the Open class.", isError: false)
    }

    func withdraw() {
        guard let id = draft.entryID else { return }
        run {
            try engine.withdraw(id)
        } success: {
            "Withdrawn."
        }
    }

    func reinstate() {
        guard let id = draft.entryID else { return }
        run {
            try engine.reinstate(id)
        } success: {
            "Reinstated."
        }
    }

    func remove(reason: String?) {
        guard let id = draft.entryID else { return }
        run {
            try engine.remove(id, reason: reason)
        } success: {
            if self.draft.entryID == id { self.newRacer() }
            return "Removed."
        }
    }

    func assignNumbers() {
        var count = 0
        run {
            count = try engine.assignNumbers().count
        } success: {
            "Numbered \(count) \(count == 1 ? "car" : "cars")."
        }
    }

    func attachPhoto(from url: URL) async {
        guard let id = draft.entryID else {
            draft.pendingPhoto = url
            message = nil
            return
        }
        do {
            try await engine.setPhoto(id, from: url)
            message = Message(text: "Photo saved.", isError: false)
        } catch is CancellationError {
        } catch {
            message = errorMessage(error)
        }
    }

    private func commit() async -> EntryID? {
        guard draft.problem == nil else {
            message = Message(text: draft.problem?.reason ?? "", isError: true)
            return nil
        }
        let id: EntryID
        do {
            id = try writeCar()
        } catch {
            message = errorMessage(error)
            return nil
        }
        guard let photo = draft.pendingPhoto else { return id }
        draft.pendingPhoto = nil
        do {
            try await engine.setPhoto(id, from: photo)
        } catch {
            message = Message(
                text: "Saved, but the photo failed: \(errorMessage(error).text)", isError: true)
            return nil
        }
        return id
    }

    private func writeCar() throws -> EntryID {
        let details = EntryDetails(
            racerName: draft.racerName, carName: draft.carName, levelID: draft.levelID,
            class: draft.racerClass, bodyType: draft.bodyType)
        var number: Int?
        if case .number(let value) = draft.number { number = value }
        let id: EntryID
        if let existing = draft.entryID {
            try engine.editEntry(existing, details, carNumber: number)
            id = existing
        } else {
            id = try engine.addEntry(details, carNumber: number)
            draft.entryID = id
        }
        if let weight = draft.weightValue, current(id)?.weight != weight {
            try engine.weigh(id, text: draft.weight)
        }
        if let entry = current(id), entry.inspection != draft.inspection {
            try engine.inspect(id, draft.inspection)
        }
        if let entry = current(id), !entry.checkedIn, !entry.isWithdrawn {
            try engine.setCheckedIn(id, true)
        }
        return id
    }

    private func current(_ id: EntryID) -> Entry? {
        snapshot.roster.first { $0.id == id }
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
