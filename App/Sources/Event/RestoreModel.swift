import DerbyStore
import Foundation
import Observation

@MainActor @Observable
final class RestoreModel {
    struct Row: Identifiable, Equatable {
        let id: Int64
        let title: String
        let timeText: String
        let sizeText: String
        let problem: String?
    }

    enum Phase { case idle, loading, loaded, restoring }

    private let session: EventSession
    private let timeZone: TimeZone
    private(set) var destination: BackupDestination?
    private(set) var summaries: [BackupSnapshotSummary] = []
    private(set) var phase = Phase.idle
    private(set) var error: RestoreMessage?
    private(set) var selection: Int64?
    var name = ""
    var parent: URL

    init(
        session: EventSession, destination: BackupDestination?, parent: URL,
        timeZone: TimeZone = .current
    ) {
        self.session = session
        self.destination = destination
        self.parent = parent
        self.timeZone = timeZone
    }

    var rows: [Row] {
        summaries.map {
            Row(
                id: $0.snapshot.timestamp.microsecondsSinceEpoch,
                title: $0.title.isEmpty ? "Untitled event" : $0.title,
                timeText: timeText($0.snapshot.timestamp),
                sizeText: Self.sizeText($0.sizeBytes),
                problem: Self.problem($0.state))
        }
    }

    var emptyMessage: String? {
        guard let destination else {
            return "No backup folder is set. Choose the folder your backups are in."
        }
        guard phase == .loaded, error == nil, summaries.isEmpty else { return nil }
        return "No backups were found in \(destination.folder.path)."
            + " Choose the folder that contains the “snapshots” folder."
    }

    var targetURL: URL? { EventFolder.url(in: parent, title: name) }

    var disabledReason: String? {
        if phase == .restoring { return "Restoring…" }
        guard let summary = selectedSummary else { return "Choose a backup to restore." }
        if let problem = Self.problem(summary.state) { return problem }
        guard let target = targetURL else { return "Enter a name for the restored event." }
        if FileManager.default.fileExists(atPath: target.path) {
            return "\(target.lastPathComponent) already exists. Choose another name."
        }
        return nil
    }

    var canRestore: Bool { disabledReason == nil }

    func select(_ id: Int64?) {
        selection = id
        name = selectedSummary.map(defaultName) ?? ""
    }

    func load() async {
        guard let destination else {
            summaries = []
            return
        }
        phase = .loading
        error = nil
        do {
            summaries = try await Task.detached { try Self.list(destination) }.value
        } catch {
            summaries = []
            self.error = RestoreMessages.message(for: error)
        }
        phase = .loaded
    }

    func use(folder: URL) async {
        destination = BackupDestination(folder: folder)
        select(nil)
        await load()
    }

    func chooseParent(_ folder: URL) {
        parent = folder
    }

    @discardableResult
    func restore() async -> Bool {
        guard canRestore, let summary = selectedSummary, let target = targetURL else { return false }
        phase = .restoring
        error = nil
        defer { phase = .loaded }
        do {
            try await session.restore(summary.snapshot, to: target)
            return true
        } catch {
            self.error = RestoreMessages.message(for: error)
            return false
        }
    }

    nonisolated static func sizeText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private nonisolated static func list(_ destination: BackupDestination) throws -> [BackupSnapshotSummary] {
        guard FileManager.default.fileExists(atPath: destination.folder.path) else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        return try destination.summaries()
    }

    private var selectedSummary: BackupSnapshotSummary? {
        summaries.first { $0.snapshot.timestamp.microsecondsSinceEpoch == selection }
    }

    private func timeText(_ timestamp: Timestamp) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(
            from: Date(timeIntervalSince1970: TimeInterval(timestamp.microsecondsSinceEpoch / 1_000_000)))
    }

    private static func problem(_ state: BackupSnapshotState) -> String? {
        switch state {
        case .restorable: nil
        case .newerSchema: "Made by a newer version of Derby. Update the app to restore it."
        case .missingAsset(let path):
            "The file \(URL(filePath: path).lastPathComponent) is missing from the backup folder."
        case .unreadable: "This backup is damaged and cannot be read."
        }
    }

    private func defaultName(for summary: BackupSnapshotSummary) -> String {
        let trimmed = summary.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = String((trimmed.isEmpty ? "Event" : trimmed).prefix(EventFolder.maxNameLength - 20))
        for attempt in 1... {
            let stem = attempt == 1 ? "\(base) (restored)" : "\(base) (restored \(attempt))"
            guard let url = EventFolder.url(in: parent, title: stem) else { return "Event (restored)" }
            if !FileManager.default.fileExists(atPath: url.path) {
                return String(url.lastPathComponent.dropLast(EventFolder.fileExtension.count + 1))
            }
        }
        return "Event (restored)"
    }
}
