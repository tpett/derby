import DerbyCore
import DerbyStore
import Foundation

public struct EventSnapshot: Sendable, Equatable {
    public var title: String
    public var troopLine: String?
    /// Nil when there is no logo, or the stored path does not resolve inside `branding/`.
    public var logoURL: URL?
    public var welcomeTimes: WelcomeTimes
}

public struct DisplayStateSnapshot: Sendable, Equatable {
    public var scene: String
    public var sceneParameters: String?
    public var manualHold: Bool

    public init(scene: String, sceneParameters: String? = nil, manualHold: Bool = false) {
        self.scene = scene
        self.sceneParameters = sceneParameters
        self.manualHold = manualHold
    }
}

/// Everything the public window needs, as an immutable value with no way back to the engine.
public struct EngineSnapshot: Sendable, Equatable {
    public var event: EventSnapshot
    public var display: DisplayStateSnapshot
    public var settings: Settings
    public var levels: [Level]
    public var roster: [Entry]
    /// The 4:3 crop of each car that has a photo.
    public var photoURLs: [EntryID: URL]
    /// True once any accepted run exists.
    public var racingStarted: Bool
    /// Active cars per level; a level with none is absent.
    public var levelCarCounts: [LevelID: Int]
    public var openClassCarCount: Int
    public var judging: JudgingSnapshot
    public var schedule: ScheduleSnapshot
    public var runOffs: RunOffSnapshot
    /// Now Racing lists lanes from the highest to the lowest.
    public var reverseLaneOrder = false

    static func load(from store: EventStore) throws -> EngineSnapshot {
        let state = try store.loadEngineState()
        let schedule = try store.loadScheduleState()
        let levels = state.levels.map(Level.init(record:))
        let roster = state.entries.map(Entry.init(record:))
        return EngineSnapshot(
            event: EventSnapshot(
                title: state.event.title.isEmpty ? RaceEngine.defaultTitle : state.event.title,
                troopLine: state.event.troopLine,
                logoURL: state.event.logoFile.flatMap { store.brandingURL(forStoredPath: $0) },
                welcomeTimes: WelcomeTimes(
                    checkin: state.event.welcomeCheckin, racing: state.event.welcomeRacing,
                    awards: state.event.welcomeAwards)),
            display: DisplayStateSnapshot(
                scene: state.display.scene, sceneParameters: state.display.sceneParameters,
                manualHold: state.display.manualHold),
            settings: state.settings.settings,
            levels: levels,
            roster: roster,
            photoURLs: Dictionary(
                state.photos.compactMap { photo in
                    photo.cropFile.flatMap { store.photoAssetURL($0) }.map {
                        (EntryID(photo.entryID), $0)
                    }
                }, uniquingKeysWith: { $1 }),
            racingStarted: state.hasAcceptedRun,
            levelCarCounts: Dictionary(
                uniqueKeysWithValues: state.levelEntryCounts.map { (LevelID($0.key), $0.value) }),
            openClassCarCount: state.openEntryCount,
            judging: JudgingSnapshot.make(
                state.judging, levels: state.levels, entries: state.entries,
                settings: state.settings.settings),
            schedule: ScheduleSnapshot(
                state: schedule, laneCount: state.settings.settings.laneCount),
            runOffs: RunOffSnapshot.make(
                levels: levels, entries: roster,
                runs: try store.loadRunRecords().map(Run.init(record:)),
                heats: schedule.heats.map(Heat.init(record:)),
                stored: try store.loadRunOffRounds(), settings: state.settings.settings),
            reverseLaneOrder: (try? TimerSettings.decode(state.settings.timerSettings))?.reverseLaneOrder
                ?? false)
    }
}

extension Entry {
    init(record: EntryRecord) {
        self.init(
            id: EntryID(record.id!), racerName: record.racerName, carName: record.carName,
            carNumber: record.carNumber, levelID: record.levelID, class: record.class,
            bodyType: record.bodyType, checkedIn: record.checkedIn, weight: record.weight,
            inspection: record.inspection, overrideReady: record.overrideReady,
            withdrawnAt: record.withdrawnAt?.date, removedAt: record.removedAt?.date,
            removedReason: record.removedReason)
    }
}

extension EventStore {
    func brandingURL(forStoredPath path: String) -> URL? {
        guard !path.hasPrefix("/") else { return nil }
        let root = brandingFolder.resolvingSymlinksInPath().path
        let resolved = folder.appendingPathComponent(path).resolvingSymlinksInPath()
        guard resolved.path.hasPrefix(root + "/") else { return nil }
        return folder.appendingPathComponent(path)
    }
}
