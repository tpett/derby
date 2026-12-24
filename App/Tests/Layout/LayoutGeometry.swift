import CoreGraphics

extension CGRect {
    /// Overlap beyond rounding noise.
    func overlaps(_ other: CGRect) -> Bool {
        insetBy(dx: 0.5, dy: 0.5).intersects(other.insetBy(dx: 0.5, dy: 0.5))
    }

    func isInside(_ bounds: CGRect) -> Bool {
        bounds.insetBy(dx: -0.5, dy: -0.5).contains(self)
    }
}
