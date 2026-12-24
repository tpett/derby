import DerbyCore
import DerbyEngine
import DerbyStore
import Foundation
import Observation

enum EventOperation: Equatable {
    case create, open
}

enum EventFailureCause: Equatable {
    case permissionDenied, diskFull, locationUnavailable, readOnly, cannotOpen, corrupt, busy, other
}

enum EventSessionError: Error, Equatable {
    case invalidName
    case alreadyExists(URL)
    case notAnEvent(URL)
    case newerSchema(URL)
    case missing(URL)
    case syncedLocationNotConfirmed
    case heatInProgress
    case unsavedChanges
    case failed(EventOperation, EventFailureCause)

    static func classify(_ error: Error, during operation: EventOperation) -> EventSessionError {
        .failed(operation, cause(of: error))
    }

    private static func cause(of error: Error) -> EventFailureCause {
        if let failure = EventStoreFailure(classifying: error) {
            switch failure {
            case .diskFull: return .diskFull
            case .readOnly: return .readOnly
            case .cannotOpen: return .cannotOpen
            case .corrupt: return .corrupt
            case .busy: return .busy
            }
        }
        let code = error as NSError
        switch (code.domain, code.code) {
        case (NSCocoaErrorDomain, NSFileWriteNoPermissionError), (NSCocoaErrorDomain, NSFileReadNoPermissionError),
            (NSPOSIXErrorDomain, Int(EACCES)), (NSPOSIXErrorDomain, Int(EPERM)):
            return .permissionDenied
        case (NSCocoaErrorDomain, NSFileWriteVolumeReadOnlyError), (NSPOSIXErrorDomain, Int(EROFS)):
            return .readOnly
        case (NSCocoaErrorDomain, NSFileWriteOutOfSpaceError), (NSPOSIXErrorDomain, Int(ENOSPC)):
            return .diskFull
        case (NSCocoaErrorDomain, NSFileNoSuchFileError), (NSCocoaErrorDomain, NSFileReadNoSuchFileError),
            (NSPOSIXErrorDomain, Int(ENOENT)):
            return .locationUnavailable
        default:
            return .other
        }
    }

    var title: String {
        switch self {
        case .invalidName, .alreadyExists, .failed(.create, _): "Couldn’t Create Event"
        case .notAnEvent, .newerSchema, .missing, .failed(.open, _): "Couldn’t Open Event"
        case .syncedLocationNotConfirmed: "Location Not Confirmed"
        case .heatInProgress: "Heat In Progress"
        case .unsavedChanges: "Unsaved Changes"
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
        case .heatInProgress:
            "A heat is armed or running. Accept or re-run it on Race Control before opening another event."
        case .unsavedChanges:
            "A screen has changes that are not saved. Save or discard them before replacing the event."
        case .failed(.create, .readOnly):
            "That location is read-only. Choose a different location, such as your Documents folder."
        case .failed(.open, .readOnly):
            "This event is on a read-only location, such as a locked disk or a read-only copy. "
                + "Open a copy on a writable disk."
        case .failed(.create, .cannotOpen):
            "Derby couldn’t create the event file there. Check that the location exists and is writable, "
                + "or choose a different location."
        case .failed(.open, .cannotOpen):
            "Derby couldn’t open the event file. Check that the drive is connected and that you have access "
                + "to it, then try again."
        case .failed(_, .corrupt):
            "The event’s database is damaged. Use Restore From Backup… to rebuild it from a backup."
        case .failed(_, .busy):
            "The event is in use by another program or window. Close it there, wait a moment, and try again."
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

struct EventStoreFactory: Sendable {
    var create: @Sendable (URL) throws -> EventStore
    var open: @Sendable (URL) throws -> EventStore

    static let live = EventStoreFactory(
        create: { try EventStore.create(at: $0) }, open: { try EventStore.open(at: $0) })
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
    let departures = DepartureRegistry()
    private let home: URL
    private let openEventStorage: any OpenEventStoring
    private let storeFactory: EventStoreFactory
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
        storeFactory: EventStoreFactory = .live,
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
        self.storeFactory = storeFactory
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
        try requireReplaceable()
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

    var replacementBlocker: EventSessionError? {
        guard let engine else { return nil }
        let racing = engine.snapshot.schedule.heats.contains { $0.status == .armed || $0.status == .running }
        return racing || engine.armingHeat != nil ? .heatInProgress : nil
    }

    private func requireReplaceable() throws {
        if let blocker = replacementBlocker { throw blocker }
        if departures.blocksReplacement { throw EventSessionError.unsavedChanges }
    }

    func beginCreate() {
        departures.requestDeparture { [weak self] in self?.isCreatingEvent = true }
    }

    func beginRestore() {
        departures.requestDeparture { [weak self] in self?.isRestoringBackup = true }
    }

    private func openAfterDeparture(_ folder: URL) {
        departures.requestDeparture { [weak self] in self?.attemptOpen(folder) }
    }

    func isOpen(_ folder: URL) -> Bool {
        guard let current = engine?.store.folder else { return false }
        return current.resolvingSymlinksInPath().path == folder.resolvingSymlinksInPath().path
    }

    func clearRecentEvents() { recents.clear() }

    func requestOpen(_ folder: URL) {
        if isOpen(folder) { return }
        if let blocker = replacementBlocker {
            lastError = blocker
            return
        }
        if let warning = locationWarning(for: folder) {
            pendingOpen = PendingOpen(folder: folder, warning: warning)
        } else {
            openAfterDeparture(folder)
        }
    }

    func handleOpenURLs(_ urls: [URL]) {
        if let first = urls.first(where: \.isFileURL) { requestOpen(first) }
    }

    func restoreLastEvent() {
        guard let path = openEventStorage.load(), !path.isEmpty else { return }
        let folder = URL(filePath: path, directoryHint: .isDirectory)
        do {
            _ = try FileManager.default.attributesOfItem(atPath: folder.path)
        } catch {
            let absent = (error as NSError).isAbsentFile
            lastError = absent ? .missing(folder) : Self.sessionError(error, during: .open)
            return
        }
        if !attemptOpen(folder), case .notAnEvent = lastError { openEventStorage.save(nil) }
    }

    func confirmPendingOpen() {
        guard let pending = pendingOpen else { return }
        pendingOpen = nil
        openAfterDeparture(pending.folder)
    }

    func cancelPendingOpen() {
        pendingOpen = nil
    }

    var branding: EventBranding {
        guard let event = engine?.snapshot.event else { return EventBranding(title: nil, logoURL: nil) }
        return EventBranding(title: event.title, logoURL: event.logoURL)
    }

    func create(_ form: CreateEventForm) throws {
        try requireReplaceable()
        guard form.canCreate, let folder = form.folderURL else { throw EventSessionError.invalidName }
        let store = try Self.translating(folder, during: .create) { try storeFactory.create(folder) }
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
        if isOpen(folder) { return }
        try requireReplaceable()
        let store: EventStore
        do {
            store = try Self.translating(folder, during: .open) { try storeFactory.open(folder) }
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

    @discardableResult
    func close() -> Bool {
        guard !departures.blocksReplacement else { return false }
        retireDisplay()
        retireTimerHub()
        retireEngine()
        engine = nil
        openEventStorage.save(nil)
        return true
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

extension NSError {
    fileprivate var isAbsentFile: Bool {
        (domain == NSCocoaErrorDomain && [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(code))
            || (domain == NSPOSIXErrorDomain && code == Int(ENOENT))
    }
}
