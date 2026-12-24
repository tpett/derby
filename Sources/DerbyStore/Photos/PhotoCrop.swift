import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum PhotoError: Error, Equatable {
    case unreadableImage
    case imageTooSmall
    case encodingFailed
    case entryNotFound(Int64)
}

struct ProcessedPhoto {
    var originalExtension: String
    var cropJPEG: Data
}

public enum PhotoCrop {
    public static let width = 1200
    public static let height = 900
    static let jpegQuality = 0.85

    public static func croppedJPEG(from data: Data) throws -> Data {
        try process(data).cropJPEG
    }

    static func process(_ data: Data) throws -> ProcessedPhoto {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            CGImageSourceGetCount(source) > 0,
            let typeIdentifier = CGImageSourceGetType(source) as String?,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let pixelWidth = properties[kCGImagePropertyPixelWidth] as? Int,
            let pixelHeight = properties[kCGImagePropertyPixelHeight] as? Int
        else { throw PhotoError.unreadableImage }

        let options =
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(pixelWidth, pixelHeight),
            ] as CFDictionary
        guard let upright = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
            throw PhotoError.unreadableImage
        }

        let units = min(upright.width / 4, upright.height / 3)
        guard units > 0 else { throw PhotoError.imageTooSmall }
        let cropWidth = units * 4
        let cropHeight = units * 3
        let region = CGRect(
            x: (upright.width - cropWidth) / 2, y: (upright.height - cropHeight) / 2,
            width: cropWidth, height: cropHeight)
        guard let cropped = upright.cropping(to: region) else { throw PhotoError.encodingFailed }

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
