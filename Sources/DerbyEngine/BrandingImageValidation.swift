import Foundation
import ImageIO
import UniformTypeIdentifiers

enum LogoValidation {
    static let maxBytes = 10 * 1024 * 1024
    static let maxPixelsPerSide = 4096
    private static let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    /// Checks size, type and dimensions from the headers, walks the PNG chunks to an intact IEND,
    /// then decodes the image, so a truncated or corrupt file is refused.
    static func validate(_ data: Data) throws {
        guard data.count <= maxBytes else { throw EngineError.logoTooLarge(bytes: data.count) }
        let looksLikePNG = data.starts(with: pngSignature)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let type = CGImageSourceGetType(source) as String?, type == UTType.png.identifier
        else { throw looksLikePNG ? EngineError.logoCorrupt : EngineError.logoNotPNG }
        guard CGImageSourceGetCount(source) >= 1,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
        else { throw EngineError.logoCorrupt }
        guard width <= maxPixelsPerSide, height <= maxPixelsPerSide else {
            throw EngineError.logoDimensionsTooLarge(width: width, height: height)
        }
        guard chunksAreIntact(data),
            CGImageSourceCreateImageAtIndex(source, 0, nil) != nil,
            CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
        else { throw EngineError.logoCorrupt }
    }

    private static func chunksAreIntact(_ data: Data) -> Bool {
        let bytes = [UInt8](data)
        var offset = pngSignature.count
        while offset + 12 <= bytes.count {
            let length = bytes[offset..<offset + 4].reduce(0) { $0 << 8 | Int($1) }
            let end = offset + 12 + length
            guard length <= bytes.count, end <= bytes.count else { return false }
            let stored = bytes[end - 4..<end].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
            guard crc32(bytes[offset + 4..<end - 4]) == stored else { return false }
            if bytes[offset + 4..<offset + 8].elementsEqual("IEND".utf8) { return true }
            offset = end
        }
        return false
    }

    private static func crc32(_ bytes: ArraySlice<UInt8>) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in bytes {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = crc & 1 == 1 ? crc >> 1 ^ 0xEDB8_8320 : crc >> 1 }
        }
        return ~crc
    }
}
