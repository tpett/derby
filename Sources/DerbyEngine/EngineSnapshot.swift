import DerbyCore
import DerbyStore
import Foundation
import GRDB

public struct EventSnapshot: Sendable, Equatable {
    public var title: String
    public var troopLine: String?
    /// Nil when there is no logo, or the stored path does not resolve inside `branding/`.
    public var logoURL: URL?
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
    /// True once any accepted run exists.
    public var racingStarted: Bool

    static func load(from store: EventStore) throws -> EngineSnapshot {
        try store.database.read { db in
            guard let event = try EventRecord.fetchOne(db),
                let settings = try SettingsRecord.fetchOne(db),
                let display = try DisplayStateRecord.fetchOne(db)
            else { throw EventStoreError.notAnEvent(store.folder) }
            let levels = try LevelRecord.order(Column("sort_order"), Column("id")).fetchAll(db)
            let accepted = try RunRecord.filter(Column("accepted_at") != nil).fetchCount(db)
            return EngineSnapshot(
                event: EventSnapshot(
                    title: event.title.isEmpty ? RaceEngine.defaultTitle : event.title,
                    troopLine: event.troopLine,
                    logoURL: event.logoFile.flatMap { store.brandingURL(forStoredPath: $0) }),
                display: DisplayStateSnapshot(
                    scene: display.scene, sceneParameters: display.sceneParameters,
                    manualHold: display.manualHold),
                settings: settings.settings,
                levels: levels.map {
                    Level(
                        id: $0.id.map(LevelID.init), name: $0.name, sortOrder: $0.sortOrder,
                        enabled: $0.enabled)
                },
                racingStarted: accepted > 0)
        }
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
