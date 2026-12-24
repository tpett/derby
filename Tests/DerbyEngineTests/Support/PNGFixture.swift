import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum PNGFixture {
    static let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    struct EncodeFailure: Error {}

    static func png(width: Int = 4, height: Int = 4, noisy: Bool = false) throws -> Data {
        try encode(width: width, height: height, noisy: noisy, type: UTType.png)
    }

    static func jpeg(width: Int = 16, height: Int = 16) throws -> Data {
        try encode(width: width, height: height, noisy: false, type: UTType.jpeg)
    }

    /// A decodable PNG followed by zero bytes, so only the file size grows.
    static func png(paddedTo total: Int) throws -> Data {
        var data = try png()
        if data.count < total { data.append(Data(count: total - data.count)) }
        return data
    }

    private static func encode(width: Int, height: Int, noisy: Bool, type: UTType) throws -> Data {
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        if noisy {
            var state: UInt32 = 12345
            for i in pixels.indices {
                state = state &* 1_664_525 &+ 1_013_904_223
                pixels[i] = UInt8(truncatingIfNeeded: state >> 24)
            }
        } else {
            for i in stride(from: 0, to: pixels.count, by: 4) {
                pixels[i] = 200
                pixels[i + 1] = 30
            }
        }
        let image: CGImage? = pixels.withUnsafeMutableBytes { buffer in
            CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
        let output = NSMutableData()
        guard let image,
            let destination = CGImageDestinationCreateWithData(
                output, type.identifier as CFString, 1, nil)
        else { throw EncodeFailure() }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw EncodeFailure() }
        return output as Data
    }
}
