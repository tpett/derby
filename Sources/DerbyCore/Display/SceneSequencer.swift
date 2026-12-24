public enum DisplayEvent: Hashable, Sendable {
    case staged
    case unstaged
    /// A heat was accepted. `raced` is the group it ran in; `.allLevels` is a mixed heat.
    case accepted(raced: DisplayGroup)
    case picked(DisplayScene)
}

/// Decides which public scene shows. Pure: the host feeds it events and clock ticks.
public struct SceneSequencer: Hashable, Sendable {
    public private(set) var scene: DisplayScene
    public private(set) var manualHold: Bool

    private enum Phase: Hashable, Sendable {
        case result(standings: DisplayGroup)
        case standings
    }

    private struct Resume: Hashable, Sendable {
        var scene: DisplayScene
        var manualHold: Bool
        var phase: Phase?
    }

    private var phase: Phase?
    private var resume: Resume?
    private var sceneStart: DisplayInstant

    /// A restored scene has no automatic sequence running, held or not.
    public init(scene: DisplayScene = .welcome, manualHold: Bool = false, since: DisplayInstant) {
        self.scene = scene
        self.manualHold = manualHold
        self.sceneStart = since
    }

    public mutating func handle(_ event: DisplayEvent, at now: DisplayInstant, settings: Settings) {
        switch event {
        case .staged:
            if scene != .nowRacing || manualHold {
                resume = Resume(scene: scene, manualHold: manualHold, phase: phase)
            }
            show(.nowRacing, at: now, phase: nil, hold: false)
        case .unstaged:
            guard scene == .nowRacing, !manualHold else { return }
            let back = resume
            resume = nil
            show(back?.scene ?? .welcome, at: now, phase: back?.phase, hold: back?.manualHold ?? false)
        case .accepted(let raced):
            guard settings.autoShowResult else { return }
            let group = Self.automaticStandings(raced: raced, grouping: settings.grouping)
            resume = nil
            show(.heatResult, at: now, phase: .result(standings: group), hold: false)
        case .picked(let picked):
            resume = nil
            show(picked, at: now, phase: nil, hold: true)
        }
    }

    public mutating func advance(to now: DisplayInstant, settings: Settings, standingsRows: Int) {
        advance(
            to: now, settings: settings,
            pages: DisplayPaging.pageCount(rows: standingsRows, topN: settings.standingsTopN))
    }

    /// Like `advance(to:settings:standingsRows:)`, with Top N counted by place so tied cars stay.
    public mutating func advance(to now: DisplayInstant, settings: Settings, standingsPlaces: [Int]) {
        advance(
            to: now, settings: settings,
            pages: DisplayPaging.pageCount(places: standingsPlaces, topN: settings.standingsTopN))
    }

    public func nextChange(settings: Settings, standingsRows: Int) -> DisplayInstant? {
        phase.map {
            deadline(
                of: $0, settings: settings,
                pages: DisplayPaging.pageCount(rows: standingsRows, topN: settings.standingsTopN))
        }
    }

    public func nextChange(settings: Settings, standingsPlaces: [Int]) -> DisplayInstant? {
        phase.map {
            deadline(
                of: $0, settings: settings,
                pages: DisplayPaging.pageCount(places: standingsPlaces, topN: settings.standingsTopN))
        }
    }

    /// Zero-based page of the standings view at `now`, counted from when the scene appeared.
    public func standingsPage(at now: DisplayInstant, settings: Settings, standingsRows: Int) -> Int {
        page(at: now, pages: DisplayPaging.pageCount(rows: standingsRows, topN: settings.standingsTopN))
    }

    public func standingsPage(at now: DisplayInstant, settings: Settings, standingsPlaces: [Int]) -> Int {
        page(at: now, pages: DisplayPaging.pageCount(places: standingsPlaces, topN: settings.standingsTopN))
    }

    private func page(at now: DisplayInstant, pages: Int) -> Int {
        guard let elapsed = now.microseconds(since: sceneStart), elapsed > 0 else { return 0 }
        let step = Int64(DisplayPaging.pageSeconds) * 1_000_000
        return Int((elapsed / step) % Int64(pages))
    }

    private mutating func advance(to now: DisplayInstant, settings: Settings, pages: Int) {
        while let phase {
            let end = deadline(of: phase, settings: settings, pages: pages)
            guard now >= end else { return }
            switch phase {
            case .result(let group): show(.standings(group), at: end, phase: .standings, hold: false)
            case .standings: show(.upNext, at: end, phase: nil, hold: false)
            }
        }
    }

    private mutating func show(
        _ next: DisplayScene, at now: DisplayInstant, phase: Phase?, hold: Bool
    ) {
        scene = next
        sceneStart = now
        self.phase = phase
        manualHold = hold
    }

    private func deadline(of phase: Phase, settings: Settings, pages: Int) -> DisplayInstant {
        switch phase {
        case .result:
            return sceneStart.adding(seconds: settings.resultSeconds)
        case .standings:
            let (pass, overflow) = pages.multipliedReportingOverflow(by: DisplayPaging.pageSeconds)
            let fullPass = pages > 1 ? (overflow ? Int.max : pass) : 0
            return sceneStart.adding(seconds: max(settings.standingsSeconds, fullPass))
        }
    }

    public static func automaticStandings(raced: DisplayGroup, grouping: Grouping) -> DisplayGroup {
        switch (raced, grouping) {
        case (.level, .mixed): .allLevels
        default: raced
        }
    }
}
