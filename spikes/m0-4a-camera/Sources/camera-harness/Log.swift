import Foundation

final class HarnessLog: @unchecked Sendable {
    private let lock = NSLock()
    private let handle: FileHandle
    private let formatter: ISO8601DateFormatter
    var onLine: (@Sendable (String) -> Void)?

    init(fileURL: URL) throws {
        guard FileManager.default.createFile(atPath: fileURL.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: fileURL.path])
        }
        handle = try FileHandle(forWritingTo: fileURL)
        formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    func write(_ text: String) {
        let line = "\(formatter.string(from: Date())) \(text)"
        lock.lock()
        print(line)
        handle.write(Data((line + "\n").utf8))
        let sink = onLine
        lock.unlock()
        sink?(line)
    }
}
