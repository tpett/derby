import Foundation

public enum PhotoSizing {
    public static func largest(supported: [PixelSize], within limit: PixelSize? = nil) -> PixelSize? {
        supported
            .filter { size in limit.map { size.width <= $0.width && size.height <= $0.height } ?? true }
            .max { $0.width * $0.height < $1.width * $1.height }
    }
}

public enum OutputDirectory {
    public static func resolve(override: String?, bundleURL: URL, executableURL: URL) -> URL {
        if let override, !override.isEmpty { return URL(fileURLWithPath: override, isDirectory: true) }
        if bundleURL.pathExtension == "app" { return bundleURL.deletingLastPathComponent() }
        return executableURL.deletingLastPathComponent().appendingPathComponent("camera-out", isDirectory: true)
    }
}
