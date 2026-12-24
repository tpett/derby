import DerbyStore
import Foundation

struct EventLocationWarning: Equatable {
    let location: SyncedLocation

    var message: String {
        "\(name) syncs to the cloud. Sync can corrupt the event database and uploads children's names and photos."
    }

    private var name: String {
        switch location {
        case .iCloudDrive: "iCloud Drive"
        case .cloudStorage: "A cloud storage folder"
        case .desktop: "Desktop"
        case .documents: "Documents"
        }
    }

    static func check(folder: URL, home: URL) -> EventLocationWarning? {
        BackupLocation.syncedLocation(of: folder, home: home).map(EventLocationWarning.init)
    }
}
