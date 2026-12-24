import Foundation

protocol SerialPortListing: Sendable {
    func portNames() -> [String]
}

/// Callout devices only: a `tty.*` node blocks until a carrier appears.
struct DeviceDirectoryPorts: SerialPortListing {
    var directory = URL(fileURLWithPath: "/dev", isDirectory: true)

    func portNames() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.filter { $0.hasPrefix("cu.") }
            .map { directory.appending(path: $0).path }
            .sorted()
    }
}
