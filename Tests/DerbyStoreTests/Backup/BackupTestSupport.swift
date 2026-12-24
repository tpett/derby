import Foundation

@testable import DerbyStore

let minute: Int64 = 60 * 1_000_000
let hour: Int64 = 60 * minute

func writeFile(_ folder: URL, _ name: String, _ text: String) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data(text.utf8).write(to: folder.appendingPathComponent(name))
}

func fileNames(_ folder: URL) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
}
