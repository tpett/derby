import CoreGraphics

struct CanvasFit: Equatable {
    var scale: CGFloat
    var origin: CGPoint
}

/// Scenes are laid out at 1920 x 1080 and scaled to the display, with bars for other ratios.
enum PublicCanvas {
    static let size = CGSize(width: 1920, height: 1080)

    static func fit(in available: CGSize) -> CanvasFit {
        guard available.width > 0, available.height > 0 else { return CanvasFit(scale: 0, origin: .zero) }
        let scale = min(available.width / size.width, available.height / size.height)
        return CanvasFit(
            scale: scale,
            origin: CGPoint(
                x: (available.width - size.width * scale) / 2,
                y: (available.height - size.height * scale) / 2))
    }
}
