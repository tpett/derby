import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct RGB: Equatable {
    var r: UInt8
    var g: UInt8
    var b: UInt8

    static let red = RGB(r: 255, g: 0, b: 0)
    static let green = RGB(r: 0, g: 255, b: 0)
    static let blue = RGB(r: 0, g: 0, b: 255)
    static let yellow = RGB(r: 255, g: 255, b: 0)
    static let magenta = RGB(r: 255, g: 0, b: 255)
    static let cyan = RGB(r: 0, g: 255, b: 255)
    static let white = RGB(r: 255, g: 255, b: 255)
    static let black = RGB(r: 0, g: 0, b: 0)

    func isClose(to other: RGB, tolerance: Int = 48) -> Bool {
        abs(Int(r) - Int(other.r)) <= tolerance && abs(Int(g) - Int(other.g)) <= tolerance
            && abs(Int(b) - Int(other.b)) <= tolerance
    }
}

struct UprightPicture {
    var width: Int
    var height: Int
    var left = 0
    var right = 0
    var top = 0
    var bottom = 0

    func color(x: Int, y: Int) -> RGB {
        if x < left { return .magenta }
        if x >= width - right { return .cyan }
        if y < top { return .white }
        if y >= height - bottom { return .black }
        switch (x < width / 2, y < height / 2) {
        case (true, true): return .red
        case (false, true): return .green
        case (true, false): return .blue
        case (false, false): return .yellow
        }
    }
}

func uprightCoordinate(
    orientation: Int, x: Int, y: Int, rawWidth w: Int, rawHeight h: Int
) -> (x: Int, y: Int) {
    switch orientation {
    case 1: return (x, y)
    case 2: return (w - 1 - x, y)
    case 3: return (w - 1 - x, h - 1 - y)
    case 4: return (x, h - 1 - y)
    case 5: return (y, x)
    case 6: return (h - 1 - y, x)
    case 7: return (h - 1 - y, w - 1 - x)
    case 8: return (y, w - 1 - x)
    default: preconditionFailure("EXIF orientation is 1 through 8")
    }
}

func makeJPEG(picture: UprightPicture, orientation: Int, withLocation: Bool = false) -> Data {
    let swaps = orientation >= 5
    let rawWidth = swaps ? picture.height : picture.width
    let rawHeight = swaps ? picture.width : picture.height
    var pixels = [UInt8](repeating: 255, count: rawWidth * rawHeight * 4)
    for y in 0..<rawHeight {
        for x in 0..<rawWidth {
            let u = uprightCoordinate(
                orientation: orientation, x: x, y: y, rawWidth: rawWidth, rawHeight: rawHeight)
            let c = picture.color(x: u.x, y: u.y)
            let i = (y * rawWidth + x) * 4
            pixels[i] = c.r
            pixels[i + 1] = c.g
            pixels[i + 2] = c.b
        }
    }
    let image = pixels.withUnsafeMutableBytes { buffer -> CGImage in
        let context = CGContext(
            data: buffer.baseAddress, width: rawWidth, height: rawHeight, bitsPerComponent: 8,
            bytesPerRow: rawWidth * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        return context.makeImage()!
    }
    var properties: [CFString: Any] = [
        kCGImagePropertyOrientation: orientation,
        kCGImageDestinationLossyCompressionQuality: 0.95,
    ]
    if withLocation {
        properties[kCGImagePropertyGPSDictionary] =
            [
                kCGImagePropertyGPSLatitude: 12.5,
                kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 45.25,
                kCGImagePropertyGPSLongitudeRef: "E",
            ] as [CFString: Any]
        properties[kCGImagePropertyExifDictionary] =
            [
                kCGImagePropertyExifUserComment: "synthetic"
            ] as [CFString: Any]
    }
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(
        data, UTType.jpeg.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    precondition(CGImageDestinationFinalize(destination))
    return data as Data
}

func makePNG(picture: UprightPicture) -> Data {
    let jpeg = makeJPEG(picture: picture, orientation: 1)
    let image = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(jpeg as CFData, nil)!, 0, nil)!
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    precondition(CGImageDestinationFinalize(destination))
    return data as Data
}

struct DecodedImage {
    var width: Int
    var height: Int
    var typeIdentifier: String?
    var orientation: Int?
    var hasLocation: Bool
    var exifUserComment: String?
    private var pixels: [UInt8]

    init?(_ data: Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        width = image.width
        height = image.height
        typeIdentifier = CGImageSourceGetType(source) as String?
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        orientation = properties?[kCGImagePropertyOrientation] as? Int
        hasLocation = properties?[kCGImagePropertyGPSDictionary] != nil
        let exif = properties?[kCGImagePropertyExifDictionary] as? [CFString: Any]
        exifUserComment = exif?[kCGImagePropertyExifUserComment] as? String
        pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        if !drawn { return nil }
    }

    func color(x: Int, y: Int) -> RGB {
        let i = (y * width + x) * 4
        return RGB(r: pixels[i], g: pixels[i + 1], b: pixels[i + 2])
    }
}
