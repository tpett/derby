import DerbyCore
import DerbyEngine
import DerbyStore
import Foundation
import Observation

enum EventOperation: Equatable {
    case create, open
}

enum EventFailureCause: Equatable {
    case permissionDenied, diskFull, locationUnavailable, other
}

enum EventSessionError: Error, Equatable {
    case invalidName
    case alreadyExists(URL)
    case notAnEvent(URL)
    case newerSchema(URL)
    case missing(URL)
    case syncedLocationNotConfirmed
    case failed(EventOperation, EventFailureCause)

    static func classify(_ error: Error, during operation: EventOperation) -> EventSessionError {
        let code = (error as NSError)
        let cause: EventFailureCause
        switch (code.domain, code.code) {
        case (NSCocoaErrorDomain, NSFileWriteNoPermissionError), (NSCocoaErrorDomain, NSFileReadNoPermissionError),
            (NSPOSIXErrorDomain, Int(EACCES)), (NSPOSIXErrorDomain, Int(EPERM)), (NSPOSIXErrorDomain, Int(EROFS)):
            cause = .permissionDenied
        case (NSCocoaErrorDomain, NSFileWriteOutOfSpaceError), (NSPOSIXErrorDomain, Int(ENOSPC)):
            cause = .diskFull
        case (NSCocoaErrorDomain, NSFileNoSuchFileError), (NSCocoaErrorDomain, NSFileReadNoSuchFileError),
            (NSPOSIXErrorDomain, Int(ENOENT)):
            cause = .locationUnavailable
        default:
            cause = .other
        }
        return .failed(operation, cause)
    }

    var title: String {
        switch self {
        case .invalidName, .alreadyExists, .failed(.create, _): "Couldn’t Create Event"
        case .notAnEvent, .newerSchema, .missing, .failed(.open, _): "Couldn’t Open Event"
        case .syncedLocationNotConfirmed: "Location Not Confirmed"
        }
    }

    var message: String {
        switch self {
        case .invalidName: "The event cannot be created with these settings."
        case .alreadyExists(let url): "\(url.lastPathComponent) already exists. Choose another name or folder."
        case .notAnEvent(let url): "\(url.lastPathComponent) is not a Derby event folder."
        case .newerSchema(let url):
            "\(url.lastPathComponent) was created by a newer version of Derby. Update the app to open it."
        case .missing(let url):
            "\(url.lastPathComponent) is not where it was last opened. If it is on an external drive, "
                + "reconnect the drive and open it again."
        case .syncedLocationNotConfirmed:
            "This location syncs to the cloud. Confirm it before restoring here."
        case .failed(.create, .permissionDenied):
            "Derby doesn’t have permission to save an event there. Choose a different location and try again."
        case .failed(.open, .permissionDenied):
            "Derby doesn’t have permission to read this event. Check the folder’s permissions in Finder."
        case .failed(_, .diskFull):
            "The disk is full. Free up space, or choose a location on another disk, then try again."
        case .failed(.create, .locationUnavailable):
            "The chosen location isn’t available. Reconnect the drive or choose a different location."
        case .failed(.open, .locationUnavailable):
            "The event’s location isn’t available. Reconnect the drive that holds it, then try again."
        case .failed(.create, .other):
            "Something went wrong while creating the event. Your entries are kept: try again or choose a different location."
        case .failed(.open, .other):
            "Derby couldn’t read this event. If it came from another computer, restore it from a backup instead."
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
    var createError: EventSessionError?
    private(set) var pendingOpen: PendingOpen?
    private let home: URL
    private let openEventStorage: any OpenEventStoring
    private let makeBackupTicker: @MainActor () -> any BackupTicker
    private let makeBackupCoordinator: (EventStore, BackupDestination, BackupSchedule) -> any BackupTriggering
    private var retirements: [ObjectIdentifier: Task<Void, Never>] = [:]
    private let restoreWorker: @Sendable (BackupSnapshot, URL) throws -> Void
    private let clock: @Sendable () -> Timestamp
    let serialPorts: any SerialPortListing

    init(
        recents: RecentEvents,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        openEventStorage: any OpenEventStoring = DiscardingOpenEventStorage(),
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
        self.openEventStorage = openEventStorage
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

    /// Finder, the Dock and Open With deliver event packages here; one event is open at a time.
    func handleOpenURLs(_ urls: [URL]) {
        if let first = urls.first(where: \.isFileURL) { requestOpen(first) }
    }

    /// Reopens the event that was open at the last quit. A failure leaves the remembered location
    /// alone so the event can be opened once its volume is back.
    func restoreLastEvent() {
        guard let path = openEventStorage.load() else { return }
        let folder = URL(filePath: path, directoryHint: .isDirectory)
        guard FileManager.default.fileExists(atPath: folder.path) else {
            lastError = .missing(folder)
            return
        }
        if !attemptOpen(folder), case .notAnEvent = lastError { openEventStorage.save(nil) }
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
        let store = try Self.translating(folder, during: .create) { try EventStore.create(at: folder) }
        do {
            let engine = try RaceEngine(store: store, clock: clock)
            try engine.setTitle(form.trimmedTitle)
            install(engine, at: folder)
        } catch {
            try? store.close()
            throw EventSessionError.classify(error, during: .create)
        }
    }

    func open(_ folder: URL) throws {
        let store: EventStore
        do {
            store = try Self.translating(folder, during: .open) { try EventStore.open(at: folder) }
        } catch let error as EventSessionError {
            if case .notAnEvent = error { recents.remove(folder) }
            throw error
        }
        do {
            install(try RaceEngine(store: store, clock: clock), at: folder)
        } catch {
            try? store.close()
            throw EventSessionError.classify(error, during: .open)
        }
    }

    func close() {
        retireDisplay()
        retireTimerHub()
        retireEngine()
        engine = nil
        openEventStorage.save(nil)
    }

    @discardableResult
    func attemptCreate(_ form: CreateEventForm) -> Bool {
        do {
            try create(form)
            createError = nil
            lastError = nil
            return true
        } catch {
            createError = Self.sessionError(error, during: .create)
            return false
        }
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
        } catch {
            lastError = Self.sessionError(error, during: .open)
            return false
        }
    }

    private static func sessionError(_ error: Error, during operation: EventOperation) -> EventSessionError {
        error as? EventSessionError ?? .classify(error, during: operation)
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
        openEventStorage.save(folder.standardizedFileURL.path)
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

    private static func translating<T>(
        _ folder: URL, during operation: EventOperation, _ body: () throws -> T
    ) throws -> T {
        do {
            return try body()
        } catch EventStoreError.alreadyExists {
            throw EventSessionError.alreadyExists(folder)
        } catch EventStoreError.notAnEvent {
            throw EventSessionError.notAnEvent(folder)
        } catch EventStoreError.newerSchema {
            throw EventSessionError.newerSchema(folder)
        } catch {
            throw EventSessionError.classify(error, during: operation)
        }
    }
}
