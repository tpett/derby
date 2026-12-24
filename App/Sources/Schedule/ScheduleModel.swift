import DerbyCore
import DerbyEngine
import Foundation
import Observation

@MainActor
@Observable
final class ScheduleModel {
    struct Message: Equatable {
        var text: String
        var isError: Bool
    }

    static let staleEdit = "The schedule changed while you were deciding. Edit the lanes again."
    static let leftOutChanged = "The cars left out changed while you were deciding. Review the list and build again."
    static let heatInProgress = "Finish or unstage the heat in progress first."

    let engine: RaceEngine
    var oneOffCounts = false
    var makeUpText = ""
    private(set) var message: Message?
    private(set) var editingHeat: Int?
    private(set) var buildReview: BuildReview?
    private var oneOffTexts: [String] = []
    private var editTexts: [String] = []
    private var editTouched = Set<Int>()
    private var editOriginal: [EntryID?] = []
    private var pending: LaneEditProposal?

    init(engine: RaceEngine) { self.engine = engine }

    private var snapshot: EngineSnapshot { engine.snapshot }
    @ObservationIgnored private(set) var previewComputations = 0
    @ObservationIgnored private var cachedPreview: (key: PreviewKey, value: SchedulePreview?)?

    private struct PreviewKey: Equatable {
        var roster: [Entry]
        var levels: [Level]
        var settings: Settings
    }

    private var preview: SchedulePreview? {
        let key = PreviewKey(
            roster: snapshot.roster, levels: snapshot.levels, settings: snapshot.settings)
        if let cachedPreview, cachedPreview.key == key { return cachedPreview.value }
        previewComputations += 1
        let value = try? engine.previewSchedule()
        cachedPreview = (key, value)
        return value
    }

    var laneCount: Int { snapshot.settings.laneCount }
    var laneHeadings: [String] { (1...max(laneCount, 1)).map { "Lane \($0)" } }
    var grouping: Grouping { snapshot.settings.grouping }
    var totalHeats: Int { preview?.totalHeats ?? 0 }

    var leftOutCount: Int { leftOut.count }

    private var leftOut: [LeftOutCar] {
        let entries = Dictionary(
            snapshot.roster.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return (preview?.excluded ?? []).compactMap { excluded in
            let reason: String
            switch excluded.reason {
            case .status(.withdrawn), .status(.removed): return nil
            case .status(let chip): reason = chip.label
            case .openClassDisabled: reason = "The Open class is turned off"
            case .noRacingLevel: reason = "Its level is turned off"
            }
            guard let entry = entries[excluded.entryID] else { return nil }
            return LeftOutCar(
                entry: entry.id, number: entry.carNumber, racerName: entry.racerName,
                carName: entry.carName, reason: reason)
        }
    }

    var overriddenText: String? {
        let ids = preview?.overridden ?? []
        guard !ids.isEmpty else { return nil }
        let entries = Dictionary(
            snapshot.roster.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let names = ids.compactMap { entries[$0] }.map {
            ($0.carNumber.map { "#\($0) " } ?? "") + $0.racerName
        }
        return "Scheduled by override: " + names.joined(separator: ", ") + "."
    }

    var seedText: String? { snapshot.schedule.seed.map { "Seed \($0)" } }

    var sections: [ScheduleSection] {
        ScheduleListing.sections(
            heats: snapshot.schedule.heats, roster: snapshot.roster, levels: snapshot.levels)
    }

    var championSection: ScheduleSection? {
        ScheduleListing.championSection(heats: snapshot.schedule.heats, roster: snapshot.roster)
    }

    var isBuilt: Bool { snapshot.schedule.seed != nil }
    var buildLabel: String { isBuilt ? "Rebuild schedule" : "Build schedule" }

    var buildBlocker: String? {
        if snapshot.racingStarted { return SettingsMessages.lockedAfterRacing }
        if snapshot.schedule.heats.contains(where: { $0.status.isActive }) {
            return Self.heatInProgress
        }
        return totalHeats == 0 ? "No car is ready to race yet." : nil
    }

    var settingsBlocker: String? {
        snapshot.racingStarted ? SettingsMessages.lockedAfterRacing : nil
    }

    func build() {
        if let blocker = buildBlocker {
            message = Message(text: blocker, isError: true)
            return
        }
        let cars = leftOut
        if cars.isEmpty {
            buildNow()
        } else {
            message = nil
            buildReview = BuildReview(leftOut: cars)
        }
    }

    private func buildNow() {
        run {
            let built = try engine.buildSchedule()
            return "Built \(built.totalHeats) \(built.totalHeats == 1 ? "heat" : "heats")."
        }
    }

    struct LeftOutCar: Equatable {
        var entry: EntryID
        var number: Int?
        var racerName: String
        var carName: String
        var reason: String
    }

    struct BuildReview: Equatable {
        var leftOut: [LeftOutCar]
        var notice: String?
    }

    func continueBuild() {
        guard let review = buildReview else { return }
        buildReview = nil
        if let blocker = buildBlocker {
            message = Message(text: blocker, isError: true)
            return
        }
        let current = leftOut
        guard current == review.leftOut else {
            if current.isEmpty {
                buildReview = nil
                message = Message(text: Self.leftOutChanged, isError: true)
            } else {
                buildReview = BuildReview(leftOut: current, notice: Self.leftOutChanged)
            }
            return
        }
        buildNow()
    }

    func cancelBuild() { buildReview = nil }

    func restore(_ heat: Int) {
        run {
            try engine.restoreHeat(heat)
            return "Heat restored."
        }
    }

    func setLaneCount(_ count: Int) {
        guard count != laneCount else { return }
        run {
            try engine.updateSettings { $0.laneCount = count }
            return nil
        }
    }

    func setGrouping(_ grouping: Grouping) {
        guard grouping != self.grouping else { return }
        run {
            try engine.updateSettings { $0.grouping = grouping }
            return nil
        }
    }

    func moveBlocker(_ id: LevelID, _ move: LevelMove) -> String? {
        let shown = sections.compactMap(\.levelID)
        guard let index = shown.firstIndex(of: id) else { return "That level has no heats." }
        switch move {
        case .up: return index == 0 ? "Already first." : nil
        case .down: return index == shown.count - 1 ? "Already last." : nil
        }
    }

    func moveLevel(_ id: LevelID, _ move: LevelMove) {
        if let blocker = moveBlocker(id, move) {
            message = Message(text: blocker, isError: true)
            return
        }
        run {
            try engine.moveLevel(id, direction: move)
            return nil
        }
    }

    var oneOffInputs: LaneInputs {
        LaneInputs.resolve(padded(oneOffTexts, to: laneCount), roster: snapshot.roster)
    }

    var oneOffBlocker: String? { oneOffInputs.blocker }

    func oneOffText(_ lane: Int) -> String { oneOffTexts.indices.contains(lane) ? oneOffTexts[lane] : "" }

    func setOneOff(lane: Int, text: String) {
        oneOffTexts = padded(oneOffTexts, to: max(laneCount, lane + 1))
        oneOffTexts[lane] = text
    }

    func addOneOff() {
        let inputs = oneOffInputs
        if let blocker = inputs.blocker {
            message = Message(text: blocker, isError: true)
            return
        }
        run {
            try engine.addOneOffHeat(lanes: inputs.lanes, counts: oneOffCounts)
            oneOffTexts = []
            oneOffCounts = false
            return "One-off heat added as the next heat."
        }
    }

    func skip(_ heat: Int) {
        run {
            try engine.skipHeat(heat)
            return "Heat skipped."
        }
    }

    func delete(_ heat: Int) {
        run {
            try engine.deleteHeat(heat)
            return "Heat deleted."
        }
    }

    var editBlocker: String? { editInputs?.blocker }

    var pendingEditWarnings: [LaneEditWarning] { pending?.warnings ?? [] }

    var warningLines: [String] {
        pendingEditWarnings.map { warning in
            let car =
                snapshot.roster.first { $0.id == warning.entry }?.carNumber.map { "#\($0)" }
                ?? "A car"
            switch warning {
            case .missesLane(_, let lane): return "\(car) would miss lane \(lane)."
            case .repeatsLane(_, let lane): return "\(car) would run lane \(lane) more than once."
            }
        }
    }

    func editPlaceholder(_ lane: Int) -> String {
        editOriginal.indices.contains(lane) && editOriginal[lane] != nil && !editTouched.contains(lane)
            ? "No number" : "#"
    }

    func editText(_ lane: Int) -> String { editTexts.indices.contains(lane) ? editTexts[lane] : "" }

    func setEditText(lane: Int, text: String) {
        guard editingHeat != nil else { return }
        editTexts = padded(editTexts, to: max(editTexts.count, lane + 1))
        editTexts[lane] = text
        editTouched.insert(lane)
        pending = nil
    }

    func beginEdit(_ heatID: Int) {
        guard let heat = snapshot.schedule.heats.first(where: { $0.id == heatID }) else {
            message = Message(text: "That heat no longer exists.", isError: true)
            return
        }
        guard heat.status == .queued else {
            message = Message(text: "Only a queued heat can be changed.", isError: true)
            return
        }
        let numbers = Dictionary(
            snapshot.roster.compactMap { entry in entry.carNumber.map { (entry.id, $0) } },
            uniquingKeysWith: { first, _ in first })
        editTexts = heat.lanes.map { lane in lane.flatMap { numbers[$0] }.map(String.init) ?? "" }
        editOriginal = heat.lanes
        editTouched = []
        editingHeat = heatID
        pending = nil
        message = nil
    }

    func cancelEdit() { closeEdit() }

    func saveEdit() {
        guard let heat = editingHeat, let inputs = editInputs else { return }
        if let blocker = inputs.blocker {
            message = Message(text: blocker, isError: true)
            return
        }
        do {
            switch try engine.editLanes(heat: heat, lanes: inputs.lanes) {
            case .applied:
                closeEdit()
                message = Message(text: "Lanes saved.", isError: false)
            case .needsConfirmation(let proposal):
                pending = proposal
                message = nil
            }
        } catch {
            fail(error)
        }
    }

    func confirmEdit() {
        guard let proposal = pending else { return }
        pending = nil
        do {
            try engine.confirm(proposal)
            closeEdit()
            message = Message(text: "Lanes saved.", isError: false)
        } catch EngineError.staleProposal {
            closeEdit()
            message = Message(text: Self.staleEdit, isError: true)
        } catch {
            fail(error)
        }
    }

    func declineWarnings() { pending = nil }

    var makeUpBlocker: String? {
        if !isBuilt { return "Build the schedule first." }
        return makeUpCar.blocker
    }

    func scheduleMakeUps() {
        if let blocker = makeUpBlocker {
            message = Message(text: blocker, isError: true)
            return
        }
        guard let car = makeUpCar.lanes.first, let id = car else { return }
        run {
            let heats = try engine.scheduleMakeUps(for: id)
            makeUpText = ""
            return heats.isEmpty
                ? "That car needs no make-up heats."
                : "Added \(heats.count) make-up \(heats.count == 1 ? "heat" : "heats")."
        }
    }

    private var makeUpCar: LaneInputs {
        let trimmed = makeUpText.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return LaneInputs(slots: [.problem(LaneInputs.badNumber)]) }
        return LaneInputs.resolve([trimmed], roster: snapshot.roster)
    }

    private var editInputs: LaneInputs? {
        guard let id = editingHeat,
            let heat = snapshot.schedule.heats.first(where: { $0.id == id })
        else { return nil }
        return LaneInputs.resolve(
            padded(editTexts, to: heat.lanes.count), roster: snapshot.roster,
            keeping: Set(heat.lanes.compactMap { $0 }), fixed: untouchedLanes(of: heat))
    }

    private func untouchedLanes(of heat: ScheduledHeat) -> [Int: EntryID] {
        var fixed: [Int: EntryID] = [:]
        for (lane, id) in heat.lanes.enumerated() where !editTouched.contains(lane) {
            if let id { fixed[lane] = id }
        }
        return fixed
    }

    private func closeEdit() {
        editingHeat = nil
        editTexts = []
        editTouched = []
        editOriginal = []
        pending = nil
    }

    private func padded(_ texts: [String], to count: Int) -> [String] {
        texts.count >= count
            ? Array(texts.prefix(count))
            : texts + [String](repeating: "", count: count - texts.count)
    }

    private func run(_ body: () throws -> String?) {
        do {
            message = try body().map { Message(text: $0, isError: false) }
        } catch {
            fail(error)
        }
    }

    private func fail(_ error: Error) {
        let text =
            (error as? EngineError).map { SettingsMessages.message(for: $0, levelName: nil) }
            ?? "Something went wrong: \(error.localizedDescription)"
        message = Message(text: text, isError: true)
    }
}
