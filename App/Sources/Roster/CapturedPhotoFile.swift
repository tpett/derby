import Foundation

/// Owns one temporary photo file and deletes it when released or when its owner goes away.
final class CapturedPhotoFile {
    private(set) var url: URL?

    deinit { remove() }

    func adopt(_ url: URL) {
        remove()
        self.url = url
    }

    /// Hands the file to the caller, who then deletes it.
    func release() -> URL? {
        defer { url = nil }
        return url
    }

    func remove() {
        if let url { try? FileManager.default.removeItem(at: url) }
        url = nil
    }
}
