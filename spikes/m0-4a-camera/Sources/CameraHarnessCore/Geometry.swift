public struct PixelSize: Equatable, Sendable {
    public let width: Int
    public let height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

public struct PixelRect: Equatable, Sendable {
    public let x: Int
    public let y: Int
    public let width: Int
    public let height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public enum Crop {
    public static func centered4x3(in size: PixelSize) -> PixelRect {
        if size.width * 3 > size.height * 4 {
            let width = size.height * 4 / 3
            return PixelRect(x: (size.width - width) / 2, y: 0, width: width, height: size.height)
        }
        let height = size.width * 3 / 4
        return PixelRect(x: 0, y: (size.height - height) / 2, width: size.width, height: height)
    }
}

public struct Size: Equatable, Sendable {
    public let width: Double
    public let height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public struct Rect: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public enum PreviewFrame {
    public static func fit4x3(in container: Size) -> Rect {
        guard container.width > 0, container.height > 0 else { return Rect(x: 0, y: 0, width: 0, height: 0) }
        let width = min(container.width, container.height * 4 / 3)
        let height = width * 3 / 4
        return Rect(x: (container.width - width) / 2, y: (container.height - height) / 2, width: width, height: height)
    }
}
