import DerbyStore
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: DerbyAuditWriter <event folder>\n".utf8))
    exit(2)
}

let store = try EventStore.open(at: URL(fileURLWithPath: arguments[1], isDirectory: true))
var sequence = 0
while true {
    let name = "w-\(sequence)"
    try store.perform("write-loop", at: Timestamp(microsecondsSinceEpoch: Int64(sequence))) { tx in
        var level = LevelRecord(name: name, sortOrder: 1000 + sequence)
        try tx.insert(&level)
        try tx.record(
            entity: "level", entityID: level.id, field: "name", old: nil, new: name, reason: nil)
    }
    print("committed \(sequence)")
    fflush(stdout)
    sequence += 1
}
