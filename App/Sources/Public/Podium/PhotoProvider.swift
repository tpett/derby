import AppKit
import DerbyCore
import Foundation

protocol PhotoProvider {
    func hasPhoto(for entry: EntryID) -> Bool
    func photoImage(for entry: EntryID) -> NSImage?
}

enum PhotoAvailability {
    static func shown(entries: [EntryID], showPhotos: Bool, provider: some PhotoProvider) -> Set<EntryID> {
        Set(
            entries.filter { PublicFit.showsPhotoTile(photosEnabled: showPhotos, hasPhoto: provider.hasPhoto(for: $0)) }
        )
    }
}

struct PhotoSize: Equatable {
    var width: Int
    var height: Int

    init(fittingWidth width: Int) {
        self.width = width / 4 * 4
        height = self.width / 4 * 3
    }
}
