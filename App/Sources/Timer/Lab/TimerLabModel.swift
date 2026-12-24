import DerbyEngine
import DerbyTimer
import Foundation
import Observation

struct LabResultRow: Equatable, Identifiable {
    var heat: Int
    var sensor: Int
    var timeText: String
    var microsecondsText: String
    var placeText: String

    var id: String { "\(heat)-\(sensor)" }
}

enum PendingChange: Equatable {
    case select(String)
    case duplicate
    case importProfile(URL)
    case close
    case exit
}

struct LabLineRow: Equatable, Identifiable {
    enum Kind: Equatable { case result, partial, gate, model, end, ignored, unmatched, failed }

    var number: Int
    var text: String
    var kind: Kind
    var detail: String

    var id: Int { number }
}

@MainActor
@Observable
final class TimerLabModel: ExitGuardedModel {
    nonisolated static let maximumFileBytes = 8 << 20
    static let maximumNoTimeMilliseconds = TimerProfile.maximumNoTimeMicroseconds / 1000
    static let hexByteLimit = 4096
    static let hexBytesPerRow = 8
    static let lineRowLimit = 200

    private(set) var custom: [TimerProfile] = []
    private(set) var problems: [ProfileProblem] = []
    private(set) var selectedID: String
    private(set) var issues: [ProfileIssue] = []
    private(set) var report = ProfileTestReport()
    private(set) var capturedBytes = Data()
    private(set) var isTesting = false
    private(set) var captureTruncated = false
    private(set) var hexRows: [String] = []
    private(set) var hexTruncated = false
    private(set) var captureState = RawCapture.State.idle
    private(set) var activeProfile: TimerProfile?
    private(set) var status: String?
    private(set) var error: String?

    var inputFormat = CaptureInput.Format.text
    var pastedText = ""
    var draft: TimerProfile {
        didSet {
            guard draft != oldValue else { return }
            issues = draft.validate()
            pruneInputs()
            retest()
        }
    }

    @ObservationIgnored private let hub: TimerHub
    @ObservationIgnored private let store: TimerProfileStore
    @ObservationIgnored private let makeCaptureLink: (@MainActor () -> (any SerialLink)?)?
    @ObservationIgnored private var capture: RawCapture?
    @ObservationIgnored private var capturedSegments: [Data] = []
    @ObservationIgnored private var testGeneration = 0
    @ObservationIgnored private var testTask: Task<Void, Never>?
    @ObservationIgnored private var loadGeneration = 0
    private var inputErrors: [String: String] = [:]
    private var inputDrafts: [String: String] = [:]
    private(set) var isConfirmingDelete = false
    private(set) var pendingChange: PendingChange?
    @ObservationIgnored var closeHandler: () -> Void = {}
    @ObservationIgnored private var exitCompletion: ((Bool) -> Void)?

    struct Recording: Sendable {
        var segments: [Data]
        var isLog: Bool
    }

    typealias RecordingLoad = Result<Recording, any Error>

    @ObservationIgnored private let readRecording: @Sendable (URL) async -> RecordingLoad

    init(
        hub: TimerHub, store: TimerProfileStore,
        makeCaptureLink: (@MainActor () -> (any SerialLink)?)? = nil,
        readRecording: @escaping @Sendable (URL) async -> RecordingLoad = TimerLabModel.readRecording
    ) {
        self.readRecording = readRecording
        self.hub = hub
        self.store = store
        self.makeCaptureLink = makeCaptureLink
        let active = (try? hub.engine.timerSettings())?.profile
        activeProfile = active
        let first = active ?? BuiltInTimerProfiles.all[0]
        selectedID = first.id
        draft = first
        reloadLibrary()
        issues = draft.validate()
        retest()
    }

    var builtIns: [TimerProfile] { BuiltInTimerProfiles.all }

    var profiles: [TimerProfile] {
        var all = builtIns + custom
        if let activeProfile, !all.contains(where: { $0.id == activeProfile.id }) { all.append(activeProfile) }
        return all
    }

    var isBuiltInSelected: Bool { builtIns.contains { $0.id == selectedID } }
    private var isSaved: Bool { custom.contains { $0.id == selectedID } }

    private var storedSelection: TimerProfile? {
        profiles.first { $0.id == selectedID }
    }

    var isDirty: Bool { !isBuiltInSelected && (storedSelection != draft || !inputErrors.isEmpty) }

    var canSaveBeforeLeaving: Bool { saveDisabledReason == nil }

    private var hasProblems: Bool { !issues.isEmpty || !inputErrors.isEmpty }

    var saveDisabledReason: String? {
        if isBuiltInSelected { return "Built-in profiles cannot be edited. Duplicate it first." }
        if hasProblems { return Self.fixFirst }
        if isSaved, !isDirty { return "Nothing has changed." }
        return nil
    }

    var deleteDisabledReason: String? {
        if isBuiltInSelected { return "Built-in profiles cannot be deleted." }
        return isSaved ? nil : "This profile is not saved on this Mac."
    }

    var clearDisabledReason: String? { hub.switchBlockedReason }

    var exportDisabledReason: String? { hasProblems ? Self.fixFirst : nil }

    var useDisabledReason: String? {
        if hasProblems { return Self.fixFirst }
        return hub.switchBlockedReason
    }

    var captureDisabledReason: String? {
        guard makeCaptureLink != nil else {
            return "Live capture is not available here. Paste bytes or open a saved log instead."
        }
        if hub.serialPort == nil {
            return "Choose a serial port under Timer Connection first, or paste bytes instead."
        }
        if hub.engine.timerState.connection != .detached {
            return "The timer is connected. Choose Manual entry under Timer Connection first."
        }
        return issues.contains { $0.field.hasPrefix("serial") } ? Self.fixFirst : nil
    }

    var isCapturing: Bool { captureState == .opening || captureState == .capturing }

    func message(for field: String) -> String? {
        if let typed = inputErrors[field] { return typed }
        let found = issues.filter { $0.field == field }.map(\.message)
        return found.isEmpty ? nil : found.joined(separator: " ")
    }

    var resultRows: [LabResultRow] {
        report.heats.enumerated().flatMap { heat, lanes in
            lanes.map { lane in
                LabResultRow(
                    heat: heat + 1, sensor: lane.lane,
                    timeText: lane.time.map { TimerTimeText.seconds(microseconds: $0) } ?? "No time",
                    microsecondsText: lane.time.map { "\($0) µs" } ?? "—",
                    placeText: lane.place.map(String.init) ?? "—")
            }
        }
    }

    var lineRows: [LabLineRow] {
        report.lines.prefix(Self.lineRowLimit).map { line in
            let (kind, detail): (LabLineRow.Kind, String)
            switch line.outcome {
            case .result(let lanes): (kind, detail) = (.result, "\(lanes.count) lanes")
            case .part(let lanes): (kind, detail) = (.partial, "\(lanes.count) lanes, waiting for the end line")
            case .gate: (kind, detail) = (.gate, "Gate opened")
            case .model(let name): (kind, detail) = (.model, "Timer name: \(name)")
            case .end: (kind, detail) = (.end, "End of results")
            case .ignored: (kind, detail) = (.ignored, "Ignored")
            case .unmatched: (kind, detail) = (.unmatched, "No rule matches this line")
            case .failed(let failure): (kind, detail) = (.failed, "Column \(failure.column): \(failure.message)")
            }
            return LabLineRow(number: line.number, text: line.text, kind: kind, detail: detail)
        }
    }

    var failureText: String? { report.firstFailure?.explanation }

    var summaryText: String {
        if !report.validationIssues.isEmpty { return "The profile has problems, so nothing was tested." }
        if capturedBytes.isEmpty { return "Capture, paste or open some timer bytes to test this profile." }
        var parts = ["\(capturedBytes.count) bytes", "\(report.lineCount) lines", "\(report.heatCount) results"]
        if report.truncatedBytes > 0 { parts.append("\(report.truncatedBytes) bytes not tested") }
        if captureTruncated { parts.append("the capture buffer filled, so later bytes were dropped") }
        if report.heatCount > report.heats.count { parts.append("showing the first \(report.heats.count) results") }
        if report.unmatchedLineCount > 0 { parts.append("\(report.unmatchedLineCount) not matched") }
        if report.unterminatedByteCount > 0 {
            parts.append("\(report.unterminatedByteCount) bytes with no line ending")
        }
        if report.missingIdentification { parts.append("no timer name seen") }
        return parts.joined(separator: ", ") + "."
    }

    func select(_ id: String) { request(.select(id)) }

    func duplicate() { request(.duplicate) }

    func close() { request(.close) }

    func saveAndContinue() {
        guard let change = pendingChange, canSaveBeforeLeaving else { return }
        pendingChange = nil
        save()
        guard !isDirty else {
            if change == .exit { finishExit(false) }
            return
        }
        perform(change)
    }

    func discardAndContinue() {
        guard let change = pendingChange else { return }
        pendingChange = nil
        if change != .close, let stored = storedSelection { replaceDraft(stored) }
        perform(change)
    }

    func cancelPendingChange() {
        if pendingChange == .exit { finishExit(false) }
        pendingChange = nil
    }

    func requestExit(_ completion: @escaping (Bool) -> Void) {
        exitCompletion = completion
        if isDirty { request(.exit) } else { finishExit(true) }
    }

    func removeRule(at index: Int) {
        inputErrors = Self.keys(of: inputErrors, removingRule: index)
        inputDrafts = Self.keys(of: inputDrafts, removingRule: index)
        draft.rules.remove(at: index)
    }

    private func finishExit(_ proceed: Bool) {
        let completion = exitCompletion
        exitCompletion = nil
        completion?(proceed)
    }

    private static func keys(of values: [String: String], removingRule index: Int) -> [String: String] {
        var kept: [String: String] = [:]
        for (key, value) in values {
            guard key.hasPrefix("rules["), let close = key.firstIndex(of: "]"),
                let position = Int(key[key.index(key.startIndex, offsetBy: 6)..<close])
            else {
                kept[key] = value
                continue
            }
            if position < index {
                kept[key] = value
            } else if position > index {
                kept["rules[\(position - 1)" + key[close...]] = value
            }
        }
        return kept
    }

    private func pruneInputs() {
        guard !inputErrors.isEmpty || !inputDrafts.isEmpty else { return }
        var live: Set<String> = [
            "laneMap.laneCount", "laneMap.offset", "noTimeAtOrAbove", "commands.arm.maskLaneCount",
        ]
        if draft.framing.kind == .fixedLength { live.insert("framing.length") }
        for (index, rule) in draft.rules.enumerated() where rule.kind.readsResults {
            live.insert("rules[\(index)].result.timeDecimals")
        }
        inputErrors = inputErrors.filter { live.contains($0.key) }
        inputDrafts = inputDrafts.filter { live.contains($0.key) }
    }

    private func request(_ change: PendingChange) {
        if pendingChange == .exit, change != .exit { finishExit(false) }
        if isDirty { pendingChange = change } else { perform(change) }
    }

    private func perform(_ change: PendingChange) {
        switch change {
        case .select(let id): performSelect(id)
        case .duplicate: performDuplicate()
        case .importProfile(let url): performImport(url)
        case .close: closeHandler()
        case .exit: finishExit(true)
        }
    }

    private func replaceDraft(_ profile: TimerProfile) {
        inputErrors = [:]
        inputDrafts = [:]
        draft = profile
        issues = draft.validate()
        retest()
    }

    private func performSelect(_ id: String) {
        guard let next = profiles.first(where: { $0.id == id }) else { return }
        selectedID = id
        replaceDraft(next)
        clearMessages()
    }

    private func performDuplicate() {
        guard let copy = attempt({ try store.duplicate(draft) }) else { return }
        reloadLibrary()
        selectedID = copy.id
        replaceDraft(copy)
        succeed("Created \(copy.name).")
    }

    func save() {
        guard saveDisabledReason == nil else {
            error = saveDisabledReason
            return
        }
        guard (attempt { try store.save(draft) }) != nil else { return }
        selectedID = draft.id
        reloadLibrary()
        succeed("Saved \(draft.name).")
    }

    func requestDelete() {
        guard deleteDisabledReason == nil else {
            error = deleteDisabledReason
            return
        }
        isConfirmingDelete = true
    }

    func cancelDelete() { isConfirmingDelete = false }

    func confirmDelete() {
        isConfirmingDelete = false
        guard deleteDisabledReason == nil else {
            error = deleteDisabledReason
            return
        }
        let name = draft.name
        guard (attempt { try store.delete(id: selectedID) }) != nil else { return }
        reloadLibrary()
        performSelect(builtIns[0].id)
        succeed("Deleted \(name).")
    }

    func importProfile(from url: URL) { request(.importProfile(url)) }

    private func performImport(_ url: URL) {
        guard let imported = attempt({ try store.importProfile(from: url) }) else { return }
        reloadLibrary()
        selectedID = imported.id
        replaceDraft(imported)
        succeed("Imported \(imported.name).")
    }

    func exportProfile(to url: URL) {
        guard exportDisabledReason == nil else {
            error = exportDisabledReason
            return
        }
        guard (attempt { try store.export(draft, to: url) }) != nil else { return }
        succeed("Exported \(draft.name) to \(url.lastPathComponent).")
    }

    func usePastedText() {
        do {
            if inputFormat == .timerLog {
                setSegments(try CaptureInput.segments(fromLog: pastedText))
            } else {
                setBytes(try CaptureInput.bytes(from: pastedText, format: inputFormat))
            }
            succeed("Testing \(capturedBytes.count) pasted bytes.")
        } catch let failure as CaptureInputError {
            error = failure.message
            status = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    func loadFile(_ url: URL) async {
        loadGeneration += 1
        let generation = loadGeneration
        let loaded = await readRecording(url)
        guard generation == loadGeneration else { return }
        switch loaded {
        case .success(let recording):
            setSegments(recording.segments)
            succeed(
                recording.isLog
                    ? "Loaded the received bytes from \(url.lastPathComponent)."
                    : "Loaded \(url.lastPathComponent) as raw bytes.")
        case .failure(let failure):
            error = Self.message(failure, file: url.lastPathComponent)
            status = nil
        }
        await settle()
    }

    private static func message(_ failure: any Error, file: String) -> String {
        if case ProfileFileError.tooLarge = failure {
            return "\(file) is too large to test; the limit is \(maximumFileBytes) bytes."
        }
        return TimerProfileStore.message(failure)
    }

    nonisolated static func readRecording(_ url: URL) async -> RecordingLoad {
        do {
            let data = try TimerProfileStore.boundedData(url, limit: maximumFileBytes)
            if let text = String(data: data, encoding: .utf8), let entries = try? TimerLog.parse(text),
                !entries.isEmpty, let segments = try? CaptureInput.segments(fromLog: text)
            {
                return .success(Recording(segments: segments, isLog: true))
            }
            return .success(Recording(segments: [data], isLog: false))
        } catch {
            return .failure(error)
        }
    }

    var noTimeMillisecondsText: String {
        inputDrafts["noTimeAtOrAbove"] ?? draft.noTimeAtOrAbove.map { String($0 / 1000) } ?? ""
    }

    func setNoTimeMilliseconds(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            acceptInput("noTimeAtOrAbove")
            draft.noTimeAtOrAbove = nil
        } else if let milliseconds = Int(trimmed), (0...Self.maximumNoTimeMilliseconds).contains(milliseconds) {
            acceptInput("noTimeAtOrAbove")
            draft.noTimeAtOrAbove = milliseconds * 1000
        } else {
            rejectInput(
                "noTimeAtOrAbove", text,
                "Enter a whole number of milliseconds, at most \(Self.maximumNoTimeMilliseconds).")
        }
    }

    func integerText(_ field: String, _ value: Int?) -> String {
        inputDrafts[field] ?? value.map(String.init) ?? ""
    }

    func setInteger(_ field: String, _ text: String, apply: (Int) -> Void) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let number = Int(trimmed) else {
            rejectInput(field, text, "Enter a whole number.")
            return
        }
        acceptInput(field)
        apply(number)
    }

    func setOptionalInteger(_ field: String, _ text: String, apply: (Int?) -> Void) {
        if text.trimmingCharacters(in: .whitespaces).isEmpty {
            acceptInput(field)
            apply(nil)
        } else {
            setInteger(field, text) { apply($0) }
        }
    }

    private func acceptInput(_ field: String) {
        inputErrors[field] = nil
        inputDrafts[field] = nil
    }

    private func rejectInput(_ field: String, _ text: String, _ message: String) {
        inputDrafts[field] = text
        inputErrors[field] = message
    }

    func startCapture() async {
        guard captureDisabledReason == nil, let link = makeCaptureLink?() else {
            error = captureDisabledReason
            return
        }
        clearMessages()
        let session = RawCapture(link: link)
        capture = session
        await session.start(settings: draft.serial)
        await refreshCapture()
    }

    func refreshCapture() async {
        guard let capture else { return }
        let state = await capture.state
        let bytes = await capture.bytes
        if state != captureState { captureState = state }
        if case .failed(let code) = state { error = "The port stopped with error \(code)." }
        let truncated = await capture.isTruncated
        if truncated != captureTruncated { captureTruncated = truncated }
        if bytes != capturedBytes { setBytes(bytes) }
    }

    func stopCapture() async {
        guard let capture else { return }
        await capture.stop()
        await refreshCapture()
        succeed("Captured \(capturedBytes.count) bytes.")
    }

    func clearCapture() async {
        await capture?.clear()
        setBytes(Data())
    }

    func useForEvent() {
        guard useDisabledReason == nil else {
            error = useDisabledReason
            return
        }
        let chosen = draft
        guard (attempt { try hub.engine.updateTimerSettings { $0.profile = chosen } }) != nil else { return }
        activeProfile = chosen
        succeed("This event now uses \(chosen.name).")
    }

    func clearEventProfile() {
        guard clearDisabledReason == nil else {
            error = clearDisabledReason
            return
        }
        guard (attempt { try hub.engine.updateTimerSettings { $0.profile = nil } }) != nil else { return }
        activeProfile = nil
        succeed("This event no longer has a timer profile.")
    }

    private func setBytes(_ bytes: Data) {
        setSegments(bytes.isEmpty ? [] : [bytes])
    }

    private func setSegments(_ segments: [Data]) {
        loadGeneration += 1
        capturedSegments = segments
        let bytes = segments.reduce(into: Data()) { $0.append($1) }
        capturedBytes = bytes
        hexRows = HexDump.lines(bytes.prefix(Self.hexByteLimit), bytesPerLine: Self.hexBytesPerRow)
        hexTruncated = bytes.count > Self.hexByteLimit
        retest()
    }

    func settle() async {
        await testTask?.value
    }

    private func retest() {
        testGeneration += 1
        let generation = testGeneration
        testTask?.cancel()
        let profile = draft
        let segments = capturedSegments
        isTesting = true
        testTask = Task { [weak self] in
            let worker = Task.detached(priority: .userInitiated) {
                ProfileTester.test(profile: profile, segments: segments)
            }
            let result = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard let self, generation == self.testGeneration else { return }
            report = result
            isTesting = false
        }
    }

    private func reloadLibrary() {
        guard let listing = attempt({ try store.list() }) else { return }
        custom = listing.profiles
        problems = listing.problems
    }

    private func attempt<T>(_ work: () throws -> T) -> T? {
        do {
            let value = try work()
            error = nil
            return value
        } catch {
            self.error = TimerProfileStore.message(error)
            status = nil
            return nil
        }
    }

    private func succeed(_ status: String) {
        self.status = status
        error = nil
    }

    private func clearMessages() {
        status = nil
        error = nil
    }

    private static let fixFirst = "Fix the highlighted fields first."
}
