import AppKit

/// Reads colors and WCAG contrast out of a rendered bitmap.
struct PixelSampling {
    struct RGB: Hashable {
        var red: Double
        var green: Double
        var blue: Double

        var luminance: Double {
            func channel(_ value: Double) -> Double {
                value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)
        }

        func contrast(with other: RGB) -> Double {
            let (a, b) = (luminance, other.luminance)
            return (max(a, b) + 0.05) / (min(a, b) + 0.05)
        }
    }

    let image: NSBitmapImageRep

    func color(x: Int, y: Int) -> RGB {
        let color = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) ?? .black
        return RGB(red: color.redComponent, green: color.greenComponent, blue: color.blueComponent)
    }

    /// The most common color in the rectangle (pixels, top-left origin), colors grouped to the nearest 1/16 per channel.
    func background(in rect: CGRect) -> RGB {
        var counts: [RGB: Int] = [:]
        for pixel in pixels(in: rect) { counts[pixel.quantized, default: 0] += 1 }
        return counts.max { $0.value < $1.value }?.key ?? RGB(red: 0, green: 0, blue: 0)
    }

    /// Contrast between the rectangle's background and the pixel furthest from it: the label's ink, or its outline.
    func labelContrast(in rect: CGRect) -> Double {
        let backdrop = background(in: rect)
        return pixels(in: rect).map { $0.contrast(with: backdrop) }.max() ?? 1
    }

    private func pixels(in rect: CGRect) -> [RGB] {
        let bounds = rect.integral.intersection(CGRect(x: 0, y: 0, width: image.pixelsWide, height: image.pixelsHigh))
        guard !bounds.isNull else { return [] }
        return (Int(bounds.minY)..<Int(bounds.maxY)).flatMap { y in
            (Int(bounds.minX)..<Int(bounds.maxX)).map { x in color(x: x, y: y) }
        }
    }
}

extension PixelSampling.RGB {
    fileprivate var quantized: PixelSampling.RGB {
        PixelSampling.RGB(
            red: (red * 15).rounded() / 15, green: (green * 15).rounded() / 15, blue: (blue * 15).rounded() / 15)
    }
}
