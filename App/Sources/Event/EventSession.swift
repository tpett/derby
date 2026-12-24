import DerbyCore
import DerbyEngine
import DerbyStore
import Foundation
import Observation

enum EventSessionError: Error, Equatable {
    case invalidName
    case alreadyExists(URL)
    case notAnEvent(URL)
    case newerSchema(URL)
    case syncedLocationNotConfirmed
    case failed(String)

    var message: String {
        switch self {
        case .invalidName: "The event cannot be created with these settings."
        case .alreadyExists(let url): "\(url.lastPathComponent) already exists. Choose another name or folder."
        case .notAnEvent(let url): "\(url.lastPathComponent) is not a Derby event folder."
        case .newerSchema(let url):
            "\(url.lastPathComponent) was created by a newer version of Derby. Update the app to open it."
        case .syncedLocationNotConfirmed:
            "This location syncs to the cloud. Confirm it before restoring here."
        case .failed(let detail): "The event could not be opened: \(detail)"
        }
    }
}

struct EventBranding: Equatable {
    static let windowTitleWithoutEvent = RaceEngine.defaultTitle

    let title: String?
    let logoURL: URL?

    init(title: String?, logoURL: URL?) {
        self.title = title
        self.logoURL = logoURL
    }

    var sidebarTitle: String? { title?.uppercased() }
    var windowTitle: String { sidebarTitle ?? Self.windowTitleWithoutEvent }
}

struct PendingOpen: Equatable {
    let folder: URL
    let warning: EventLocationWarning
}

@MainActor @Observable
final class EventSession {
    private(set) var engine: RaceEngine?
    private(set) var timerHub: TimerHub?
    private(set) var display: PublicDisplayController?
    private(set) var sceneAlert = ScenePickAlert(display: nil)
    private(set) var recents: RecentEvents
    var isCreatingEvent = false
    var isRestoringBackup = false
    var lastError: EventSessionError?
    private(set) var pendingOpen: PendingOpen?
    private let home: URL
    private let makeBackupTicker: @MainActor () -> any BackupTicker
    private let makeBackupCoordinator: (EventStore, BackupDestination, BackupSchedule) -> any BackupTriggering
    private var retirements: [ObjectIdentifier: Task<Void, Never>] = [:]
    private let restoreWorker: @Sendable (BackupSnapshot, URL) throws -> Void
    private let clock: @Sendable () -> Timestamp
    let serialPorts: any SerialPortListing

    init(
        recents: RecentEvents,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        makeBackupTicker: @escaping @MainActor () -> any BackupTicker = { ClockBackupTicker() },
        makeBackupCoordinator:
            @escaping (EventStore, BackupDestination, BackupSchedule) ->
            any BackupTriggering = RaceEngine.liveBackupCoordinator,
        restoreWorker: @escaping @Sendable (BackupSnapshot, URL) throws -> Void = { try $0.restore(to: $1) },
        clock: @escaping @Sendable () -> Timestamp = RaceEngine.systemClock,
        serialPorts: any SerialPortListing = DeviceDirectoryPorts()
    ) {
        self.recents = recents
        self.home = home
        self.restoreWorker = restoreWorker
        self.clock = clock
        self.serialPorts = serialPorts
        self.makeBackupTicker = makeBackupTicker
        self.makeBackupCoordinator = makeBackupCoordinator
    }

    var backUpNowBlocker: String? {
        guard let engine else { return BackupMessages.noEvent }
        return BackupMessages.blocker(engine.backupStatus.readiness)
    }

    func backUpNow() {
        try? engine?.backUpNow()
    }

    /// Resolves once every retired event has finished its last backup and closed its store.
    func waitForRetirement() async {
        while let task = retirements.values.first { await task.value }
    }

    func waitForRetirement(of engine: RaceEngine) async {
        await retirements[ObjectIdentifier(engine)]?.value
    }

    /// Rebuilds the snapshot into a new event folder off the main actor, then opens it. A synced
    /// location must be confirmed first: nothing is created without it. Cancelling the calling
    /// task stops the copy before publication, and the open event stays open on any failure.
    func restore(_ snapshot: BackupSnapshot, to target: URL, allowSyncedLocation: Bool) async throws {
        if !allowSyncedLocation, locationWarning(for: target) != nil {
            throw EventSessionError.syncedLocationNotConfirmed
        }
        let worker = restoreWorker
        let work = Task.detached { try worker(snapshot, target) }
        try await withTaskCancellationHandler {
            try await work.value
        } onCancel: {
            work.cancel()
        }
        try open(target)
    }

    func locationWarning(for folder: URL) -> EventLocationWarning? {
        EventLocationWarning.check(folder: folder, home: home)
    }

    func requestOpen(_ folder: URL) {
        if let warning = locationWarning(for: folder) {
            pendingOpen = PendingOpen(folder: folder, warning: warning)
        } else {
            attemptOpen(folder)
        }
    }

    func confirmPendingOpen() {
        guard let pending = pendingOpen else { return }
        pendingOpen = nil
        attemptOpen(pending.folder)
    }

    func cancelPendingOpen() {
        pendingOpen = nil
    }

    var branding: EventBranding {
        guard let event = engine?.snapshot.event else { return EventBranding(title: nil, logoURL: nil) }
        return EventBranding(title: event.title, logoURL: event.logoURL)
    }

    func create(_ form: CreateEventForm) throws {
        guard form.canCreate, let folder = form.folderURL else { throw EventSessionError.invalidName }
        let store = try Self.translating(folder) { try EventStore.create(at: folder) }
        do {
            let engine = try RaceEngine(store: store, clock: clock)
            try engine.setTitle(form.trimmedTitle)
            install(engine, at: folder)
        } catch {
            try? store.close()
            throw EventSessionError.failed(String(describing: error))
        }
    }

    func open(_ folder: URL) throws {
        let store: EventStore
        do {
            store = try Self.translating(folder) { try EventStore.open(at: folder) }
        } catch let error as EventSessionError {
            if case .notAnEvent = error { recents.remove(folder) }
            throw error
        }
        do {
            install(try RaceEngine(store: store, clock: clock), at: folder)
        } catch {
            try? store.close()
            throw EventSessionError.failed(String(describing: error))
        }
    }

    func close() {
        retireDisplay()
        retireTimerHub()
        retireEngine()
        engine = nil
    }

    @discardableResult
    func attemptCreate(_ form: CreateEventForm) -> Bool {
        attempt { try create(form) }
    }

    @discardableResult
    func attemptOpen(_ folder: URL) -> Bool {
        attempt { try open(folder) }
    }

    private func attempt(_ body: () throws -> Void) -> Bool {
        do {
            try body()
            lastError = nil
            return true
        } catch let error as EventSessionError {
            lastError = error
        } catch {
            lastError = .failed(String(describing: error))
        }
        return false
    }

    private func install(_ newEngine: RaceEngine, at folder: URL) {
        retireDisplay()
        retireTimerHub()
        retireEngine()
        engine = newEngine
        newEngine.startBackups(ticker: makeBackupTicker(), makeCoordinator: makeBackupCoordinator)
        timerHub = TimerHub(engine: newEngine)
        display = PublicDisplayController(engine: newEngine)
        sceneAlert = ScenePickAlert(display: display)
        recents.record(folder)
    }

    private func retireEngine() {
        guard let old = engine else { return }
        old.stopBackups()
        let key = ObjectIdentifier(old)
        // A backup stuck on an unreachable volume holds only its own store open; the UI never waits.
        retirements[key] = Task { @MainActor [weak self] in
            await old.waitForBackups()
            try? old.store.close()
            self?.retirements[key] = nil
        }
    }

    private func retireDisplay() {
        display?.stop()
        display = nil
        sceneAlert = ScenePickAlert(display: nil)
    }

    private func retireTimerHub() {
        guard let hub = timerHub else { return }
        timerHub = nil
        Task { await hub.detach() }
    }

    private static func translating<T>(_ folder: URL, _ body: () throws -> T) throws -> T {
        do {
            return try body()
        } catch EventStoreError.alreadyExists {
            throw EventSessionError.alreadyExists(folder)
        } catch EventStoreError.notAnEvent {
            throw EventSessionError.notAnEvent(folder)
        } catch EventStoreError.newerSchema {
            throw EventSessionError.newerSchema(folder)
        } catch {
            throw EventSessionError.failed(String(describing: error))
        }
    }
}
