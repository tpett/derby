import AppKit
import DerbyCore
import DerbyEngine
import Foundation
import Observation

/// Runs the public scene sequence from engine state, open window or not. The engine's
/// `displayEvent` is a one-slot mailbox: events in one main-actor turn collapse to the newest, and a
/// serial already applied is skipped (see architecture.md).
@MainActor @Observable
final class PublicDisplayController {
    enum PickOutcome: Equatable {
        case shown
        case needsConfirmation(String)
    }

    enum ConfirmOutcome: Equatable {
        case shown
        case renewed(String)
        case nothingPending
    }

    struct PendingPick: Equatable {
        var scene: DisplayScene
        var message: String
        fileprivate var facts: String
    }

    private(set) var snapshot: EngineSnapshot
    private(set) var sequencer: SceneSequencer
    private(set) var now: DisplayInstant
    private(set) var resultHeat: Int?
    private(set) var reveal: PodiumReveal?
    private(set) var pager: DesignAwardsPager?
    private(set) var pendingPick: PendingPick?

    let photos: FilePhotoProvider
    let slideshowSeed: UInt64
    let startedAt = Date()

    @ObservationIgnored private var seenSerial: Int
    @ObservationIgnored private var resultGroup: DisplayGroup?
    @ObservationIgnored private var persisted: (scene: DisplayScene, hold: Bool)
    @ObservationIgnored private var logo: (url: URL, image: NSImage)?
    @ObservationIgnored private let clock: () -> DisplayInstant
    @ObservationIgnored private let persist: (DisplayScene, Bool) -> Void
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []

    init(
        snapshot: EngineSnapshot, seenSerial: Int, clock: @escaping () -> DisplayInstant,
        persist: @escaping (DisplayScene, Bool) -> Void,
        slideshowSeed: UInt64 = UInt64.random(in: .min ... .max)
    ) {
        let stored = snapshot.display
        let start = clock()
        self.snapshot = snapshot
        self.seenSerial = seenSerial
        self.clock = clock
        self.persist = persist
        self.slideshowSeed = slideshowSeed
        now = start
        photos = FilePhotoProvider(urls: snapshot.photoURLs)
        sequencer = SceneSequencer(scene: stored.displayScene, manualHold: stored.manualHold, since: start)
        persisted = (stored.displayScene, stored.manualHold)
        refreshDerived()
    }

    convenience init(engine: RaceEngine) {
        self.init(
            snapshot: engine.snapshot, seenSerial: engine.displayEvent?.serial ?? 0,
            clock: Self.systemClock,
            persist: { [weak engine] scene, hold in try? engine?.setDisplayScene(scene, manualHold: hold) })
        follow(engine)
        tasks.append(
            Task { [weak self] in
                while !Task.isCancelled {
                    self?.tick()
                    try? await Task.sleep(for: .milliseconds(500))
                }
            })
    }

    nonisolated static func systemClock() -> DisplayInstant {
        DisplayInstant(microseconds: Int64(ProcessInfo.processInfo.systemUptime * 1_000_000))
    }

    func stop() {
        for task in tasks { task.cancel() }
        tasks = []
    }

    var scene: DisplayScene { sequencer.scene }

    var isRunning: Bool { !tasks.isEmpty }

    var takesKeys: Bool {
        switch scene {
        case .podium, .designAwards: true
        default: false
        }
    }

    var standingsPage: Int {
        guard case .standings(let group) = scene else { return 0 }
        return sequencer.standingsPage(
            at: now, settings: snapshot.settings, standingsPlaces: places(of: group))
    }

    struct SceneIdentity: Hashable {
        var scene: DisplayScene
        var awardGroup: String?
    }

    var sceneIdentity: SceneIdentity {
        SceneIdentity(scene: scene, awardGroup: pager?.current?.label)
    }

    func logoImage() -> NSImage? {
        guard let url = snapshot.event.logoURL else { return nil }
        if let logo, logo.url == url { return logo.image }
        guard let image = NSImage(contentsOf: url) else { return nil }
        logo = (url, image)
        return image
    }

    func receive(snapshot next: EngineSnapshot, notice: DisplayEventNotice?) {
        if next != snapshot {
            snapshot = next
            photos.update(urls: next.photoURLs)
        }
        if let notice, notice.serial > seenSerial {
            seenSerial = notice.serial
            pendingPick = nil
            apply(notice.event)
        }
        refreshDerived()
        persistIfChanged()
    }

    func tick() {
        now = clock()
        guard let group = standingsGroupInSequence else { return }
        sequencer.advance(to: now, settings: snapshot.settings, standingsPlaces: places(of: group))
        refreshDerived()
        persistIfChanged()
    }

    func pick(_ scene: DisplayScene) -> PickOutcome {
        if let message = warning(before: scene) {
            pendingPick = PendingPick(scene: scene, message: message, facts: facts(of: scene))
            return .needsConfirmation(message)
        }
        show(scene)
        return .shown
    }

    /// Shows the scene only if what the warning described still holds; otherwise asks again.
    @discardableResult
    func confirmPendingPick() -> ConfirmOutcome {
        guard let pending = pendingPick else { return .nothingPending }
        let current = facts(of: pending.scene)
        if current != pending.facts, let message = warning(before: pending.scene) {
            pendingPick = PendingPick(scene: pending.scene, message: message, facts: current)
            return .renewed(message)
        }
        show(pending.scene)
        return .shown
    }

    func cancelPendingPick() {
        pendingPick = nil
    }

    /// Reveal and pager keys. Returns whether the current scene takes keys at all.
    func handle(_ key: DesignAwardsPager.Key) -> Bool {
        guard takesKeys else { return false }
        switch scene {
        case .podium:
            switch DesignAwardsPager.move(for: key) {
            case .next: reveal?.revealNext()
            case .previous: reveal?.hideAll()
            }
            return true
        case .designAwards:
            if pager?.handle(key) == true, let group = pager?.current {
                sequencer.handle(
                    .picked(.designAwards(level: group.level, bodyType: group.bodyType)), at: clock(),
                    settings: snapshot.settings)
                persistIfChanged()
            }
            return true
        default:
            return false
        }
    }

    private func show(_ scene: DisplayScene) {
        pendingPick = nil
        sequencer.handle(.picked(scene), at: clock(), settings: snapshot.settings)
        reveal = nil
        pager = nil
        if scene == .heatResult { resultHeat = PublicSnapshotData(snapshot).latestAcceptedHeat }
        refreshDerived()
        persistIfChanged()
    }

    private func apply(_ event: DisplayEvent) {
        sequencer.handle(event, at: clock(), settings: snapshot.settings)
        guard case .accepted(let raced) = event, scene == .heatResult else { return }
        resultHeat = PublicSnapshotData(snapshot).latestAcceptedHeat
        resultGroup = SceneSequencer.automaticStandings(raced: raced, grouping: snapshot.settings.grouping)
    }

    private var standingsGroupInSequence: DisplayGroup? {
        switch scene {
        case .heatResult: resultGroup
        case .standings(let group): group
        default: nil
        }
    }

    private func places(of group: DisplayGroup) -> [Int] {
        PublicSnapshotData(snapshot).standings(for: group).rows.map(\.place)
    }

    private func warning(before scene: DisplayScene) -> String? {
        let data = PublicSnapshotData(snapshot)
        switch scene {
        case .podium(let group):
            return PodiumTieWarning.check(
                standings: data.standings(for: PublicSnapshotData.displayGroup(group)),
                awardsPerLevel: snapshot.settings.awardsPerLevel)?.message
        case .designAwards:
            return DesignAwardsWarning.check(report: snapshot.judging.report)?.message
        default:
            return nil
        }
    }

    private func facts(of scene: DisplayScene) -> String {
        let data = PublicSnapshotData(snapshot)
        switch scene {
        case .podium(let group):
            let standings = data.standings(for: PublicSnapshotData.displayGroup(group))
            let rows = standings.rows.map { "\($0.entry.rawValue):\($0.place):\($0.isProvisional)" }
            let ties = standings.awardTies.map { "\($0.place):\($0.entries.map(\.rawValue))" }
            return "\(snapshot.settings.awardsPerLevel)|\(rows)|\(ties)"
        case .designAwards:
            return data.designAwardGroups.map { group in
                "\(group.label):\(group.undecidedCount):"
                    + group.awards.map { "\($0.title)=\($0.winner.rawValue)" }.joined(separator: ",")
            }.joined(separator: ";")
        default:
            return ""
        }
    }

    private func refreshDerived() {
        let data = PublicSnapshotData(snapshot)
        switch scene {
        case .podium(let group):
            let steps = data.podiumSteps(for: group)
            var next = reveal ?? PodiumReveal(group: group, steps: steps)
            next.update(group: group, steps: steps)
            if reveal != next { reveal = next }
            if pager != nil { pager = nil }
        case .designAwards(let level, let bodyType):
            let groups = data.designAwardGroups
            var next = pager ?? DesignAwardsPager(groups: groups, start: (level, bodyType))
            next.update(groups: groups)
            if pager != next { pager = next }
            if reveal != nil { reveal = nil }
        default:
            if reveal != nil { reveal = nil }
            if pager != nil { pager = nil }
        }
    }

    private func persistIfChanged() {
        let current = (scene: sequencer.scene, hold: sequencer.manualHold)
        guard current != persisted else { return }
        persisted = current
        persist(current.scene, current.hold)
    }

    private func follow(_ engine: RaceEngine) {
        withObservationTracking {
            _ = engine.snapshot
            _ = engine.displayEvent
        } onChange: { [weak self, weak engine] in
            Task { @MainActor in
                guard let self, let engine, !self.tasks.isEmpty else { return }
                self.receive(snapshot: engine.snapshot, notice: engine.displayEvent)
                self.follow(engine)
            }
        }
    }
}
