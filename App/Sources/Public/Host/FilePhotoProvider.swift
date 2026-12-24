import DerbyCore
import Foundation

/// Reads each car's 4:3 crop from disk the first time a scene asks for it.
final class FilePhotoProvider: PhotoProvider {
    private var urls: [EntryID: URL]
    private let cache = NSCache<NSURL, NSData>()

    init(urls: [EntryID: URL]) {
        self.urls = urls
        cache.countLimit = 64
    }

    func update(urls next: [EntryID: URL]) {
        urls = next
    }

    func hasPhoto(for entry: EntryID) -> Bool {
        guard let url = urls[entry] else { return false }
        return cache.object(forKey: url as NSURL) != nil || FileManager.default.isReadableFile(atPath: url.path)
    }

    func photoData(for entry: EntryID) -> Data? {
        guard let url = urls[entry] else { return nil }
        if let cached = cache.object(forKey: url as NSURL) { return cached as Data }
        guard let data = try? Data(contentsOf: url) else { return nil }
        cache.setObject(data as NSData, forKey: url as NSURL)
        return data
    }
}
