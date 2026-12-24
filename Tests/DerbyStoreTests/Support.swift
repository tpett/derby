import Foundation

@testable import DerbyStore

func withTemporaryFolder<T>(_ body: (URL) throws -> T) throws -> T {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("derby-store-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    return try body(root)
}

@discardableResult
func withStore<T>(_ body: (EventStore) throws -> T) throws -> T {
    try withTemporaryFolder { root in
        let store = try EventStore.create(at: root.appendingPathComponent("Spring 2027.derby"))
        defer { try? store.close() }
        return try body(store)
    }
}

func at(_ micros: Int64) -> Timestamp { Timestamp(microsecondsSinceEpoch: micros) }
