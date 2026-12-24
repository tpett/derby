import Foundation

protocol SerialPortListing: Sendable {
    /// System ports are the Bluetooth and debug-console nodes every Mac lists.
    func portNames(includeSystem: Bool) -> [String]
}

/// Callout devices only: a `tty.*` node blocks until a carrier appears.
struct DeviceDirectoryPorts: SerialPortListing {
    var directory = URL(fileURLWithPath: "/dev", isDirectory: true)

    func portNames(includeSystem: Bool) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.filter { $0.hasPrefix("cu.") && (includeSystem || !Self.isSystemPort($0)) }
            .map { directory.appending(path: $0).path }
            .sorted()
    }

    private static func isSystemPort(_ name: String) -> Bool {
        name.contains("Bluetooth") || name.contains("debug-console")
    }
}
