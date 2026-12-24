import Foundation

final class SpikeLog {
    static let shared = SpikeLog()
    var onLine: ((String) -> Void)?
    private let formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private let fileHandle: FileHandle?

    private init() {
        let dir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("out")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("projector.log")
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        fileHandle = try? FileHandle(forWritingTo: url)
        _ = try? fileHandle?.seekToEnd()
    }

    func evt(_ text: String) {
        let line = "\(formatter.string(from: Date())) evt \(text)"
        print(line)
        fileHandle?.write(Data((line + "\n").utf8))
        onLine?(line)
    }
}
