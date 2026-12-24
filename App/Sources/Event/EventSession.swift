import DerbyEngine
import DerbyStore
import Foundation
import Observation

enum EventSessionError: Error, Equatable {
    case invalidName
    case alreadyExists(URL)
    case notAnEvent(URL)
    case failed(String)

    var message: String {
        switch self {
        case .invalidName: "The event cannot be created with these settings."
        case .alreadyExists(let url): "\(url.lastPathComponent) already exists. Choose another name or folder."
        case .notAnEvent(let url): "\(url.lastPathComponent) is not a Derby event folder."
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

@MainActor @Observable
final class EventSession {
    private(set) var engine: RaceEngine?
    private(set) var recents: RecentEvents
    var isCreatingEvent = false
    var lastError: EventSessionError?

    init(recents: RecentEvents) {
        self.recents = recents
    }

    var branding: EventBranding {
        guard let event = engine?.snapshot.event else { return EventBranding(title: nil, logoURL: nil) }
        return EventBranding(title: event.title, logoURL: event.logoURL)
    }

    func create(_ form: CreateEventForm) throws {
        guard form.canCreate, let folder = form.folderURL else { throw EventSessionError.invalidName }
        let store = try Self.translating(folder) { try EventStore.create(at: folder) }
        do {
            let engine = try RaceEngine(store: store)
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
            install(try RaceEngine(store: store), at: folder)
        } catch {
            try? store.close()
            throw EventSessionError.failed(String(describing: error))
        }
    }

    func close() {
        try? engine?.store.close()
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
        try? engine?.store.close()
        engine = newEngine
        recents.record(folder)
    }

    private static func translating<T>(_ folder: URL, _ body: () throws -> T) throws -> T {
        do {
            return try body()
        } catch EventStoreError.alreadyExists {
            throw EventSessionError.alreadyExists(folder)
        } catch EventStoreError.notAnEvent {
            throw EventSessionError.notAnEvent(folder)
        } catch {
            throw EventSessionError.failed(String(describing: error))
        }
    }
}
