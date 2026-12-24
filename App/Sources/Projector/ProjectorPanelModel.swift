import DerbyCore
import DerbyEngine
import Foundation
import Observation

struct ProjectorStatus: Equatable {
    enum Tone: Equatable { case neutral, good, warning }

    var text: String
    var tone: Tone
}

struct ProjectorWarningAction {
    var title: String
    var perform: @MainActor () -> Void
}

struct ProjectorDisplayChoice: Identifiable, Equatable {
    var uuid: String
    var title: String
    var isChosen: Bool

    var id: String { uuid }
}

@MainActor @Observable
final class ProjectorPanelModel {
    private(set) var error: String?
    private var secondsDrafts: [SettingsField: String] = [:]
    private var secondsErrors: [SettingsField: String] = [:]

    @ObservationIgnored private let engine: RaceEngine
    @ObservationIgnored private let display: PublicDisplayController?
    @ObservationIgnored private let host: ProjectorHost?

    init(engine: RaceEngine, display: PublicDisplayController?, host: ProjectorHost?) {
        self.engine = engine
        self.display = display
        self.host = host
    }

    var hasWindowControls: Bool { host != nil }

    var buttons: [ProjectorSceneButton] {
        let snapshot = engine.snapshot
        let current = display?.scene
        return ProjectorSceneKind.allCases.map { kind in
            let isCurrent = current.map(ProjectorSceneKind.init) == kind
            let choices = Self.choices(for: kind, in: snapshot).map { choice in
                ProjectorSceneChoice(title: choice.title, scene: choice.scene, isCurrent: choice.scene == current)
            }
            let sceneToShow =
                kind.hasGroups
                ? (isCurrent ? current : choices.first?.scene) : Self.plainScene(kind)
            return ProjectorSceneButton(
                kind: kind, isCurrent: isCurrent, choices: choices, sceneToShow: sceneToShow,
                blocker: blocker(kind, hasChoices: !choices.isEmpty, snapshot: snapshot))
        }
    }

    @discardableResult
    func show(_ button: ProjectorSceneButton) -> PublicDisplayController.PickOutcome? {
        guard button.blocker == nil, let sceneToShow = button.sceneToShow else { return nil }
        return display?.pick(sceneToShow)
    }

    @discardableResult
    func show(_ choice: ProjectorSceneChoice) -> PublicDisplayController.PickOutcome? {
        display?.pick(choice.scene)
    }

    var autoShowResult: Bool { engine.snapshot.settings.autoShowResult }

    func setAutoShowResult(_ value: Bool) {
        apply { $0.autoShowResult = value }
    }

    var showPhotos: Bool { engine.snapshot.settings.showPhotos }

    func setShowPhotos(_ value: Bool) {
        apply { $0.showPhotos = value }
    }

    func secondsText(_ field: SettingsField) -> String {
        secondsDrafts[field] ?? String(seconds(field, in: engine.snapshot.settings))
    }

    func setSeconds(_ field: SettingsField, _ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let value = Int(trimmed), Settings.sceneSecondsRange.contains(value) else {
            secondsDrafts[field] = text
            secondsErrors[field] = SettingsMessages.invalid(field)
            return
        }
        secondsDrafts[field] = nil
        secondsErrors[field] = nil
        apply {
            switch field {
            case .resultSeconds: $0.resultSeconds = value
            default: $0.standingsSeconds = value
            }
        }
    }

    func message(for field: SettingsField) -> String? { secondsErrors[field] }

    private func seconds(_ field: SettingsField, in settings: Settings) -> Int {
        field == .resultSeconds ? settings.resultSeconds : settings.standingsSeconds
    }

    private func apply(_ edit: @Sendable (inout Settings) -> Void) {
        do {
            try engine.updateSettings(edit)
            error = nil
        } catch let failure as EngineError {
            error = SettingsMessages.message(for: failure, levelName: nil)
        } catch {
            self.error = error.localizedDescription
        }
    }

    var windowStatus: ProjectorStatus {
        guard let host else { return ProjectorStatus(text: "Public screen unavailable", tone: .neutral) }
        switch host.plan {
        case .closed:
            return ProjectorStatus(text: "Public screen closed", tone: .neutral)
        case .show(let screen, _):
            let pattern = host.showsTestPattern ? ", showing the test pattern" : ""
            return ProjectorStatus(text: "Public screen open on \(screen.name)\(pattern)", tone: .good)
        case .hidden(let warning):
            return ProjectorStatus(text: "Public screen hidden: \(Self.reason(warning))", tone: .warning)
        }
    }

    var headerLine: String {
        let scene = display.map { ProjectorSceneKind($0.scene).title } ?? "no scene"
        return "Projector: \(scene) · \(windowStatus.text)"
    }

    var warning: ProjectorWarning? { host?.warning }

    var warningAction: ProjectorWarningAction? {
        guard let host, case .displayIdentityChanged(let screen) = host.warning else { return nil }
        return ProjectorWarningAction(title: "Use \u{201C}\(screen.name)\u{201D}") {
            host.confirmReturnedDisplay(screen.uuid)
        }
    }

    var windowToggleTitle: String { host?.isOpen == true ? "Close public screen" : "Open public screen" }

    func toggleWindow() {
        guard let host else { return }
        if host.isOpen { host.close() } else { host.open() }
    }

    var testPatternTitle: String { host?.showsTestPattern == true ? "Hide test pattern" : "Show test pattern" }

    var testPatternBlocker: String? { host?.isOpen == true ? nil : "Open the public screen first." }

    func toggleTestPattern() {
        guard let host, host.isOpen else { return }
        host.showsTestPattern.toggle()
    }

    var displayChoices: [ProjectorDisplayChoice] {
        guard let host else { return [] }
        return host.screens.map {
            ProjectorDisplayChoice(uuid: $0.uuid, title: Self.title(of: $0), isChosen: $0.uuid == host.chosenUUID)
        }
    }

    var displayTitle: String {
        guard let host, let chosen = host.chosenUUID else { return "First external display" }
        return displayChoices.first { $0.uuid == chosen }?.title ?? "Remembered display is not connected"
    }

    func chooseDisplay(_ uuid: String) {
        host?.choose(uuid)
    }

    private func blocker(_ kind: ProjectorSceneKind, hasChoices: Bool, snapshot: EngineSnapshot) -> String? {
        guard display != nil else { return "The public display is not running." }
        switch kind {
        case .heatResult:
            return PublicSnapshotData(snapshot).latestAcceptedHeat == nil ? "No heat has been accepted yet." : nil
        case .standings:
            return hasChoices ? nil : "No cars have been checked in to rank yet."
        case .podium:
            return hasChoices ? nil : "No cars have been checked in to show a podium for."
        case .designAwards:
            return hasChoices ? nil : "No design awards are set up. Add judges and awards in Design Judging."
        case .nowRacing, .upNext, .welcome:
            return nil
        }
    }

    private static func plainScene(_ kind: ProjectorSceneKind) -> DisplayScene? {
        switch kind {
        case .nowRacing: .nowRacing
        case .heatResult: .heatResult
        case .upNext: .upNext
        case .welcome: .welcome
        case .standings, .podium, .designAwards: nil
        }
    }

    private static func choices(
        for kind: ProjectorSceneKind, in snapshot: EngineSnapshot
    ) -> [(title: String, scene: DisplayScene)] {
        let levels = snapshot.levels.filter { $0.enabled && (snapshot.levelCarCounts[$0.id ?? LevelID(0)] ?? 0) > 0 }
            .sorted { $0.sortOrder < $1.sortOrder }
            .compactMap { level in level.id.map { (level.name, $0) } }
        let open = snapshot.settings.openClassEnabled
        let champion = snapshot.champion.standings != nil
        switch kind {
        case .standings:
            var list: [(String, DisplayScene)] =
                [("All levels", .standings(.allLevels))] + levels.map { ($0.0, .standings(.level($0.1))) }
            if open { list.append(("Open class", .standings(.open))) }
            if champion { list.append(("Champion race", .standings(.champion))) }
            return list
        case .podium:
            var list: [(String, DisplayScene)] = levels.map { ($0.0, .podium(.level($0.1))) }
            if open { list.append(("Open class", .podium(.open))) }
            if champion { list.append(("Champion race", .podium(.champion))) }
            return list
        case .designAwards:
            return PublicSnapshotData(snapshot).designAwardGroups.map {
                ($0.label, .designAwards(level: $0.level, bodyType: $0.bodyType))
            }
        default:
            return []
        }
    }

    private static func title(of screen: ProjectorScreen) -> String {
        screen.isMain ? "\(screen.name) (this Mac)" : screen.name
    }

    private static func reason(_ warning: ProjectorWarning) -> String {
        switch warning {
        case .noDisplay: "no projector display was found"
        case .displayLost: "the display is disconnected"
        case .mirrored: "the displays are mirrored"
        case .displayIdentityChanged: "the display came back as a new device and needs confirming"
        }
    }
}
