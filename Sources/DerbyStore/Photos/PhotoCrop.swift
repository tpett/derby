import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum PhotoError: Error, Equatable {
    case unreadableImage
    case imageTooSmall
    case imageTooLarge
    case encodingFailed
    case entryNotFound(Int64)
}

struct ProcessedPhoto {
    var originalExtension: String
    var cropJPEG: Data
}

struct PixelRect: Equatable, Sendable {
    var x: Int
    var y: Int
    var width: Int
    var height: Int
}

public enum PhotoCrop {
    public static let width = 1200
    public static let height = 900
    static let jpegQuality = 0.85
    static let maxSourcePixels = 64_000_000

    public static func croppedJPEG(from data: Data) throws -> Data {
        try process(data).cropJPEG
    }

    /// The largest exact 4:3 rectangle centered in the image, or nil when 4x3 pixels do not fit.
    static func cropRect(width: Int, height: Int) -> PixelRect? {
        let units = min(width / 4, height / 3)
        guard units > 0 else { return nil }
        let cropWidth = units * 4
        let cropHeight = units * 3
        return PixelRect(
            x: (width - cropWidth) / 2, y: (height - cropHeight) / 2,
            width: cropWidth, height: cropHeight)
    }

    /// The smallest decode size that still leaves the crop at output width.
    static func decodeMaxPixelSize(width: Int, height: Int, crop: PixelRect) -> Int {
        let longest = max(width, height)
        guard crop.width > Self.width else { return longest }
        let (scaled, overflow) = longest.multipliedReportingOverflow(by: Self.width)
        guard !overflow else { return longest }
        return min(longest, (scaled + crop.width - 1) / crop.width)
    }

    static func process(_ data: Data, maxSourcePixels: Int = Self.maxSourcePixels) throws
        -> ProcessedPhoto
    {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            CGImageSourceGetCount(source) > 0,
            let typeIdentifier = CGImageSourceGetType(source) as String?,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let pixelWidth = properties[kCGImagePropertyPixelWidth] as? Int,
            let pixelHeight = properties[kCGImagePropertyPixelHeight] as? Int
        else { throw PhotoError.unreadableImage }

        let (pixels, overflow) = pixelWidth.multipliedReportingOverflow(by: pixelHeight)
        guard !overflow, pixels <= maxSourcePixels else { throw PhotoError.imageTooLarge }

        let swapsAxes = ((properties[kCGImagePropertyOrientation] as? Int) ?? 1) >= 5
        let uprightWidth = swapsAxes ? pixelHeight : pixelWidth
        let uprightHeight = swapsAxes ? pixelWidth : pixelHeight
        guard let plannedCrop = cropRect(width: uprightWidth, height: uprightHeight) else {
            throw PhotoError.imageTooSmall
        }

        let options =
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: decodeMaxPixelSize(
                    width: uprightWidth, height: uprightHeight, crop: plannedCrop),
            ] as CFDictionary
        guard let upright = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
            throw PhotoError.unreadableImage
        }
        guard let rect = cropRect(width: upright.width, height: upright.height) else {
            throw PhotoError.imageTooSmall
        }
        guard
            let cropped = upright.cropping(
                to: CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height))
        else { throw PhotoError.encodingFailed }

        return ProcessedPhoto(
            originalExtension: fileExtension(forTypeIdentifier: typeIdentifier),
            cropJPEG: try encode(scaled(cropped)))
    }

    private static func fileExtension(forTypeIdentifier identifier: String) -> String {
        guard let type = UTType(identifier), type != .jpeg else { return "jpg" }
        return type.preferredFilenameExtension ?? "img"
    }

    private static func scaled(_ image: CGImage) throws -> CGImage {
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw PhotoError.encodingFailed }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let result = context.makeImage() else { throw PhotoError.encodingFailed }
        return result
    }

    private static func encode(_ image: CGImage) throws -> Data {
        let output = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                output, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw PhotoError.encodingFailed }
        CGImageDestinationAddImage(
            destination, image,
            [kCGImageDestinationLossyCompressionQuality: jpegQuality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw PhotoError.encodingFailed }
        return output as Data
    }
}
