import AppKit
import DerbyCore
import Foundation
import ImageIO
import Observation

struct PreparedPhoto: @unchecked Sendable {
    var image: NSImage
}

/// Decodes each car's crop off the main actor and publishes availability when it is ready, so a
/// scene only reads memory. A file that cannot be decoded is unavailable and is not retried.
@Observable
final class FilePhotoProvider: PhotoProvider, @unchecked Sendable {
    typealias Loader = @Sendable (URL) async -> PreparedPhoto?

    static let maxPixels: CGFloat = 960

    private var urls: [EntryID: URL]
    private var images: [URL: NSImage] = [:]
    @ObservationIgnored private var failed: Set<URL> = []
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let load: Loader

    init(urls: [EntryID: URL], load: @escaping Loader = { FilePhotoProvider.decode($0) }) {
        self.urls = urls
        self.load = load
        start()
    }

    func update(urls next: [EntryID: URL]) {
        urls = next
        let wanted = Set(next.values)
        images = images.filter { wanted.contains($0.key) }
        start()
    }

    func waitUntilIdle() async {
        await task?.value
    }

    func hasPhoto(for entry: EntryID) -> Bool {
        photoImage(for: entry) != nil
    }

    func photoImage(for entry: EntryID) -> NSImage? {
        urls[entry].flatMap { images[$0] }
    }

    nonisolated static func decode(_ url: URL) -> PreparedPhoto? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxPixels),
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return PreparedPhoto(image: NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)))
    }

    private func start() {
        let prior = task
        task = Task { @MainActor [weak self] in
            await prior?.value
            await self?.loadMissing()
        }
    }

    @MainActor
    private func loadMissing() async {
        let missing = Set(urls.values).subtracting(images.keys).subtracting(failed)
        for url in missing.sorted(by: { $0.path < $1.path }) {
            let prepared = await load(url)
            if let prepared {
                if Set(urls.values).contains(url) { images[url] = prepared.image }
            } else {
                failed.insert(url)
            }
        }
    }
}
