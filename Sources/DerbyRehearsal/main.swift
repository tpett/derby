import DerbyEngine
import DerbyStore
import Foundation

let usage = "usage: DerbyRehearsal <new event folder, ending in .derby> [seed]\n"
let arguments = CommandLine.arguments
guard arguments.count == 2 || arguments.count == 3, arguments[1].hasSuffix(".derby"),
    let seed = arguments.count == 3 ? UInt64(arguments[2]) : 2027
else {
    FileHandle.standardError.write(Data(usage.utf8))
    exit(2)
}

let folder = URL(fileURLWithPath: arguments[1], isDirectory: true)
if let synced = BackupLocation.syncedLocation(of: folder, home: FileManager.default.homeDirectoryForCurrentUser) {
    FileHandle.standardError.write(
        Data("warning: \(folder.path) is in a synced location (\(synced)); sync can corrupt SQLite.\n".utf8))
}
do {
    try RehearsalEvent.create(at: folder, seed: seed)
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
}
print("Created \(folder.path) with 24 invented racers (seed \(seed)). Open it with File > Open Event.")
