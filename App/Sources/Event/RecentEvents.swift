import Foundation

protocol RecentEventsStoring: Sendable {
    func load() -> [String]
    func save(_ paths: [String])
}

struct UserDefaultsRecentEventsStorage: RecentEventsStoring {
    static let key = "recentEventFolders"

    func load() -> [String] {
        UserDefaults.standard.stringArray(forKey: Self.key) ?? []
    }

    func save(_ paths: [String]) {
        UserDefaults.standard.set(paths, forKey: Self.key)
    }
}

protocol OpenEventStoring: Sendable {
    func load() -> String?
    func save(_ path: String?)
}

struct UserDefaultsOpenEventStorage: OpenEventStoring {
    static let key = "openEventFolder"

    func load() -> String? {
        UserDefaults.standard.string(forKey: Self.key).flatMap { $0.isEmpty ? nil : $0 }
    }

    func save(_ path: String?) {
        UserDefaults.standard.set(path, forKey: Self.key)
    }
}

struct DiscardingOpenEventStorage: OpenEventStoring {
    func load() -> String? { nil }
    func save(_ path: String?) {}
}

struct RecentEvents {
    static let limit = 10

    private let storage: any RecentEventsStoring
    private var paths: [String]

    var urls: [URL] { paths.map { URL(filePath: $0, directoryHint: .isDirectory) } }

    init(storage: any RecentEventsStoring) {
        self.storage = storage
        var seen = Set<String>()
        paths = storage.load().compactMap { Self.normalised($0) }
            .filter { seen.insert($0).inserted }
        paths = Array(paths.prefix(Self.limit))
    }

    mutating func record(_ url: URL) {
        guard let path = Self.normalised(url.path) else { return }
        paths.removeAll { $0 == path }
        paths.insert(path, at: 0)
        paths = Array(paths.prefix(Self.limit))
        storage.save(paths)
    }

    mutating func remove(_ url: URL) {
        guard let path = Self.normalised(url.path), paths.contains(path) else { return }
        paths.removeAll { $0 == path }
        storage.save(paths)
    }

    mutating func clear() {
        paths = []
        storage.save(paths)
    }

    private static func normalised(_ path: String) -> String? {
        guard path.hasPrefix("/") else { return nil }
        return URL(filePath: path).standardizedFileURL.path
    }
}
