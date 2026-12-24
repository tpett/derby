import DerbyCore
import DerbyEngine
import DerbyStore
import Foundation
import Observation

@MainActor
@Observable
final class SettingsModel {
    enum Status: Equatable {
        case saved
        case needsAttention(Int)
        case awaitingConfirmation
    }

    var title = ""
    var troopLine = ""
    var welcomeCheckin = ""
    var welcomeRacing = ""
    var welcomeAwards = ""
    var weightLimit = ""
    var awardsPerLevel = ""
    var finalistsPerLevel = ""
    var standingsTopN = ""
    var backupFolder = ""

    private(set) var errors: [SettingsFieldID: String] = [:]
    private(set) var pending: ScoringProposal?
    private(set) var backupWarnings: [String] = []
    private(set) var logoNote: String?
    private(set) var isChangingLogo = false

    @ObservationIgnored let engine: RaceEngine
    @ObservationIgnored private let assessBackup: @Sendable (URL) -> [BackupWarning]

    init(engine: RaceEngine, assessBackup: (@Sendable (URL) -> [BackupWarning])? = nil) {
        self.engine = engine
        let eventFolder = engine.store.folder
        self.assessBackup =
            assessBackup ?? { destination in
                let assessment = try? BackupLocation.assess(
                    destination: destination, eventFolder: eventFolder,
                    home: FileManager.default.homeDirectoryForCurrentUser)
                return assessment?.warnings ?? []
            }
        for field in Self.draftFields { syncDraft(of: field) }
    }

    var settings: Settings { engine.snapshot.settings }
    var levels: [Level] { engine.snapshot.levels }

    var status: Status {
        if pending != nil { return .awaitingConfirmation }
        return errors.isEmpty ? .saved : .needsAttention(errors.count)
    }

    var groupingLockedReason: String? {
        engine.snapshot.racingStarted ? SettingsMessages.lockedAfterRacing : nil
    }

    var preview: BrandingPreview {
        BrandingPreview(title: title, troopLine: troopLine, logoURL: engine.snapshot.event.logoURL)
    }

    var pendingLines: [String] { pending.map(SettingsMessages.lines(for:)) ?? [] }

    func commit(_ field: SettingsFieldID) {
        switch field {
        case .title: attempt(.title) { try engine.setTitle(title) }
        case .troopLine: attempt(.troopLine) { try engine.setTroopLine(troopLine) }
        case .welcomeCheckin:
            commitWelcome(.welcomeCheckin) { $0.checkin = welcomeCheckin }
        case .welcomeRacing:
            commitWelcome(.welcomeRacing) { $0.racing = welcomeRacing }
        case .welcomeAwards:
            commitWelcome(.welcomeAwards) { $0.awards = welcomeAwards }
        case .setting(.weightLimit):
            guard let weight = Weight(parsing: weightLimit) else {
                return fail(field, SettingsMessages.weightFormat)
            }
            edit(.weightLimit) { $0.weightLimit = weight }
        case .setting(.awardsPerLevel):
            guard let value = Self.whole(awardsPerLevel) else {
                return fail(field, SettingsMessages.oneToThree)
            }
            edit(.awardsPerLevel) { $0.awardsPerLevel = value }
        case .setting(.finalistsPerLevel):
            guard let value = Self.whole(finalistsPerLevel) else {
                return fail(field, SettingsMessages.oneToThree)
            }
            edit(.finalistsPerLevel) { $0.finalistsPerLevel = value }
        case .setting(.standingsTopN):
            let text = standingsTopN.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty {
                edit(.standingsTopN) { $0.standingsTopN = nil }
            } else if let value = Self.whole(text) {
                edit(.standingsTopN) { $0.standingsTopN = value }
            } else {
                fail(field, SettingsMessages.positiveWhole)
            }
        case .setting(.backupFolder):
            let text = backupFolder.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.isEmpty || text.hasPrefix("/") else {
                return fail(field, SettingsMessages.fullPath)
            }
            edit(.backupFolder) { $0.backupFolder = text.isEmpty ? nil : text }
        case .setting, .logo, .level:
            break
        }
    }

    func edit(_ field: SettingsField, _ change: @escaping @Sendable (inout Settings) -> Void) {
        guard pending == nil else { return }
        let id = SettingsFieldID.setting(field)
        do {
            switch try engine.updateSettings(change) {
            case .applied:
                errors[id] = nil
                syncDraft(of: id)
            case .needsConfirmation(let proposal):
                errors[id] = nil
                pending = proposal
            }
        } catch {
            record(error, for: id)
        }
    }

    func confirmPending() {
        guard let proposal = pending else { return }
        pending = nil
        let id = SettingsFieldID.setting(proposal.changes.first?.field ?? .weightLimit)
        do {
            try engine.confirm(proposal)
            errors[id] = nil
        } catch {
            record(error, for: id)
        }
        syncDrafts(of: proposal)
    }

    func cancelPending() {
        guard let proposal = pending else { return }
        pending = nil
        syncDrafts(of: proposal)
    }

    func setLevel(_ id: LevelID, enabled: Bool) {
        let field = SettingsFieldID.level(id)
        let name = levels.first { $0.id == id }?.name
        do {
            try engine.setLevelEnabled(id, enabled: enabled)
            errors[field] = nil
        } catch {
            record(error, for: field, levelName: name)
        }
    }

    func chooseLogo(_ url: URL) async {
        isChangingLogo = true
        defer { isChangingLogo = false }
        do {
            let update = try await engine.setLogo(from: url)
            errors[.logo] = nil
            noteCleanup(update)
        } catch {
            record(error, for: .logo)
        }
    }

    func removeLogo() {
        do {
            noteCleanup(try engine.removeLogo())
            errors[.logo] = nil
        } catch {
            record(error, for: .logo)
        }
    }

    private static let draftFields: [SettingsFieldID] = [
        .title, .troopLine, .welcomeCheckin, .welcomeRacing, .welcomeAwards,
        .setting(.weightLimit), .setting(.awardsPerLevel), .setting(.finalistsPerLevel),
        .setting(.standingsTopN), .setting(.backupFolder),
    ]

    private static func whole(_ text: String) -> Int? {
        Int(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func commitWelcome(_ field: SettingsFieldID, _ set: (inout WelcomeTimes) -> Void) {
        var times = engine.snapshot.event.welcomeTimes
        set(&times)
        attempt(field) { try engine.setWelcomeTimes(times) }
    }

    private func attempt(_ field: SettingsFieldID, _ work: () throws -> Void) {
        do {
            try work()
            errors[field] = nil
            syncDraft(of: field)
        } catch {
            record(error, for: field)
        }
    }

    private func fail(_ field: SettingsFieldID, _ message: String) {
        errors[field] = message
    }

    private func record(_ error: Error, for field: SettingsFieldID, levelName: String? = nil) {
        if let error = error as? EngineError {
            errors[field] = SettingsMessages.message(for: error, levelName: levelName)
        } else {
            errors[field] = error.localizedDescription
        }
    }

    private func noteCleanup(_ update: LogoUpdate) {
        logoNote =
            update.cleanupIssues.isEmpty
            ? nil : "The previous logo file could not be removed from the event folder."
    }

    private func syncDrafts(of proposal: ScoringProposal) {
        for change in proposal.changes { syncDraft(of: .setting(change.field)) }
    }

    private func syncDraft(of field: SettingsFieldID) {
        let event = engine.snapshot.event
        switch field {
        case .title: title = event.title
        case .troopLine: troopLine = event.troopLine ?? ""
        case .welcomeCheckin: welcomeCheckin = event.welcomeTimes.checkin ?? ""
        case .welcomeRacing: welcomeRacing = event.welcomeTimes.racing ?? ""
        case .welcomeAwards: welcomeAwards = event.welcomeTimes.awards ?? ""
        case .setting(.weightLimit): weightLimit = settings.weightLimit.text
        case .setting(.awardsPerLevel): awardsPerLevel = String(settings.awardsPerLevel)
        case .setting(.finalistsPerLevel): finalistsPerLevel = String(settings.finalistsPerLevel)
        case .setting(.standingsTopN): standingsTopN = settings.standingsTopN.map(String.init) ?? ""
        case .setting(.backupFolder):
            backupFolder = settings.backupFolder ?? ""
            backupWarnings =
                settings.backupFolder.map {
                    var seen: [String] = []
                    for text in assessBackup(URL(fileURLWithPath: $0)).map(
                        SettingsMessages.backupWarning)
                    where !seen.contains(text) { seen.append(text) }
                    return seen
                } ?? []
        case .setting, .logo, .level:
            break
        }
    }
}
