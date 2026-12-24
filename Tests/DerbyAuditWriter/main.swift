import DerbyStore
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 3, let barrier = Int(arguments[2]) else {
    FileHandle.standardError.write(
        Data("usage: DerbyAuditWriter <event folder> <barrier sequence>\n".utf8))
    exit(2)
}

let store = try EventStore.open(at: URL(fileURLWithPath: arguments[1], isDirectory: true))
for sequence in 0... {
    let name = "w-\(sequence)"
    try store.perform("write-loop", at: Timestamp(microsecondsSinceEpoch: Int64(sequence))) { tx in
        var level = LevelRecord(name: name, sortOrder: 1000 + sequence)
        try tx.insert(&level)
        try tx.update(
            EventRecord(title: name),
            changes: [FieldChange(field: "title", old: sequence == 0 ? "" : "w-\(sequence - 1)", new: name)],
            reason: nil)
        if sequence == barrier {
            print("barrier \(sequence)")
            fflush(stdout)
            while true { sleep(60) }
        }
    }
    print("committed \(sequence)")
    fflush(stdout)
}
