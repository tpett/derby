import DerbyCore
import Foundation
import GRDB
import Testing

@testable import DerbyStore

struct PhotoPipelineTests {
    static let orientations = Array(1...8)
    static let landscape = UprightPicture(width: 1600, height: 996, left: 136, right: 136)
    static let portrait = UprightPicture(width: 1000, height: 1600, top: 425, bottom: 425)

    @Test(arguments: [
        (1600, 1000, PixelRect(x: 134, y: 0, width: 1332, height: 999)),
        (1601, 1001, PixelRect(x: 134, y: 1, width: 1332, height: 999)),
        (1000, 1600, PixelRect(x: 0, y: 425, width: 1000, height: 750)),
        (1001, 1601, PixelRect(x: 0, y: 425, width: 1000, height: 750)),
        (800, 600, PixelRect(x: 0, y: 0, width: 800, height: 600)),
        (1200, 900, PixelRect(x: 0, y: 0, width: 1200, height: 900)),
        (4, 3, PixelRect(x: 0, y: 0, width: 4, height: 3)),
        (5, 4, PixelRect(x: 0, y: 0, width: 4, height: 3)),
        (7, 10, PixelRect(x: 1, y: 3, width: 4, height: 3)),
        (10, 7, PixelRect(x: 1, y: 0, width: 8, height: 6)),
    ])
    func cropRectangleIsTheLargestCenteredExactFourByThree(
        width: Int, height: Int, expected: PixelRect
    ) {
        #expect(PhotoCrop.cropRect(width: width, height: height) == expected)
    }

    @Test(arguments: [(3, 3), (4, 2), (2, 3), (1, 1), (0, 5), (5, 0), (-4, 3)])
    func noCropRectangleWhenFourByThreeDoesNotFit(size: (Int, Int)) {
        #expect(PhotoCrop.cropRect(width: size.0, height: size.1) == nil)
    }

    @Test func cropRectangleSurvivesHugeDimensions() {
        let rect = PhotoCrop.cropRect(width: Int.max, height: Int.max)
        #expect(rect != nil)
    }

    @Test(arguments: [(800, 600), (1200, 900), (1000, 1600), (1601, 1001)])
    func smallCropsAreDecodedAtFullSize(size: (Int, Int)) throws {
        let rect = try #require(PhotoCrop.cropRect(width: size.0, height: size.1))
        let expected = rect.width <= PhotoCrop.width ? max(size.0, size.1) : nil
        if let expected {
            #expect(PhotoCrop.decodeMaxPixelSize(width: size.0, height: size.1, crop: rect) == expected)
        }
    }

    @Test func decodeSizeKeepsAtLeastTheOutputResolutionInTheCrop() throws {
        for (w, h) in [(2400, 1800), (4032, 3024), (3024, 4032), (9001, 5003)] {
            let rect = try #require(PhotoCrop.cropRect(width: w, height: h))
            let size = PhotoCrop.decodeMaxPixelSize(width: w, height: h, crop: rect)
            let scaledCropWidth = rect.width * size / max(w, h)
            #expect(scaledCropWidth >= PhotoCrop.width - 1, "\(w)x\(h)")
            #expect(size <= max(w, h))
        }
    }

    @Test(arguments: orientations)
    func everyOrientationComesOutUprightAt1200By900(orientation: Int) throws {
        let jpeg = makeJPEG(picture: Self.landscape, orientation: orientation)
        let out = try #require(DecodedImage(try PhotoCrop.croppedJPEG(from: jpeg)))
        #expect(out.width == 1200)
        #expect(out.height == 900)
        #expect(out.typeIdentifier == "public.jpeg")
        #expect(out.orientation == nil)
        let quadrants: [(x: Int, y: Int, RGB)] = [
            (300, 225, .red), (900, 225, .green), (300, 675, .blue), (900, 675, .yellow),
        ]
        for (x, y, expected) in quadrants {
            #expect(out.color(x: x, y: y).isClose(to: expected), "orientation \(orientation) at \(x),\(y)")
        }
    }

    @Test(arguments: orientations)
    func portraitSourceIsCroppedAroundItsCenter(orientation: Int) throws {
        let jpeg = makeJPEG(picture: Self.portrait, orientation: orientation)
        let out = try #require(DecodedImage(try PhotoCrop.croppedJPEG(from: jpeg)))
        #expect(out.width == 1200)
        #expect(out.height == 900)
        #expect(out.color(x: 300, y: 225).isClose(to: .red))
        #expect(out.color(x: 900, y: 675).isClose(to: .yellow))
    }

    @Test(arguments: [
        UprightPicture(width: 1601, height: 997, left: 136, right: 137),
        UprightPicture(width: 1001, height: 1601, top: 425, bottom: 426),
        UprightPicture(width: 1600, height: 1000, left: 134, right: 134, top: 0, bottom: 1),
        UprightPicture(width: 1000, height: 1600, left: 0, right: 0, top: 425, bottom: 425),
        UprightPicture(width: 1201, height: 1001, left: 0, right: 1, top: 50, bottom: 51),
    ])
    func cropRemovesExactlyTheMarginsOnBothAxes(picture: UprightPicture) throws {
        let jpeg = makeJPEG(picture: picture, orientation: 1)
        let out = try #require(DecodedImage(try PhotoCrop.croppedJPEG(from: jpeg)))
        let corners: [(x: Int, y: Int, RGB)] = [
            (8, 8, .red), (1191, 8, .green), (8, 891, .blue), (1191, 891, .yellow),
        ]
        for (x, y, expected) in corners {
            #expect(out.color(x: x, y: y).isClose(to: expected), "\(picture.width)x\(picture.height) at \(x),\(y)")
        }
    }

    @Test func exactFourByThreeInputKeepsItsEdges() throws {
        let picture = UprightPicture(width: 800, height: 600, left: 40, right: 40, top: 30, bottom: 30)
        let out = try #require(
            DecodedImage(try PhotoCrop.croppedJPEG(from: makeJPEG(picture: picture, orientation: 1))))
        #expect(out.width == 1200)
        #expect(out.height == 900)
        #expect(out.color(x: 10, y: 450).isClose(to: .magenta))
        #expect(out.color(x: 1190, y: 450).isClose(to: .cyan))
        #expect(out.color(x: 600, y: 10).isClose(to: .white))
        #expect(out.color(x: 600, y: 890).isClose(to: .black))
    }

    @Test func nonJPEGSourceIsAccepted() throws {
        let out = try #require(DecodedImage(try PhotoCrop.croppedJPEG(from: makePNG(picture: Self.landscape))))
        #expect(out.width == 1200)
        #expect(out.height == 900)
        #expect(out.typeIdentifier == "public.jpeg")
    }

    @Test func cropCarriesNoLocationOrExifMetadata() throws {
        let jpeg = makeJPEG(picture: Self.landscape, orientation: 6, withLocation: true)
        let original = try #require(DecodedImage(jpeg))
        #expect(original.hasLocation)
        #expect(original.exifUserComment == "synthetic")
        let out = try #require(DecodedImage(try PhotoCrop.croppedJPEG(from: jpeg)))
        #expect(!out.hasLocation)
        #expect(out.exifUserComment == nil)
        #expect(out.orientation == nil)
    }

    @Test func undecodableDataThrows() {
        #expect(throws: PhotoError.unreadableImage) {
            try PhotoCrop.croppedJPEG(from: Data("not an image".utf8))
        }
        #expect(throws: PhotoError.unreadableImage) {
            try PhotoCrop.croppedJPEG(from: Data())
        }
    }

    @Test(arguments: [(3, 3), (4, 2), (2, 3), (1, 1)])
    func imagesTooSmallToHoldAFourByThreeRectangleThrow(size: (Int, Int)) throws {
        let jpeg = makeJPEG(picture: UprightPicture(width: size.0, height: size.1), orientation: 1)
        #expect(throws: PhotoError.imageTooSmall) {
            try PhotoCrop.croppedJPEG(from: jpeg)
        }
    }

    @Test func smallestAcceptedImageIsFourByThree() throws {
        let jpeg = makeJPEG(picture: UprightPicture(width: 4, height: 3), orientation: 1)
        let out = try #require(DecodedImage(try PhotoCrop.croppedJPEG(from: jpeg)))
        #expect(out.width == 1200)
        #expect(out.height == 900)
    }

    @Test(arguments: [1, 6])
    func sourceAboveThePixelLimitIsRejectedBeforeDecoding(orientation: Int) throws {
        let atLimit = makeJPEG(picture: UprightPicture(width: 10, height: 10), orientation: orientation)
        let overLimit = makeJPEG(picture: UprightPicture(width: 11, height: 10), orientation: orientation)
        _ = try PhotoCrop.process(atLimit, maxSourcePixels: 100)
        #expect(throws: PhotoError.imageTooLarge) {
            try PhotoCrop.process(overLimit, maxSourcePixels: 100)
        }
    }

    @Test func defaultPixelLimitAdmitsAFortyEightMegapixelPhone() {
        #expect(PhotoCrop.maxSourcePixels >= 8064 * 6048)
    }
}
