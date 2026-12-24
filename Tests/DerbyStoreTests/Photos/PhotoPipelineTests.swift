import DerbyCore
import Foundation
import GRDB
import Testing

@testable import DerbyStore

struct PhotoPipelineTests {
    static let orientations = Array(1...8)
    static let landscape = UprightPicture(width: 1600, height: 1000, band: 100)
    static let portrait = UprightPicture(width: 1000, height: 1600, band: 100)

    @Test(arguments: orientations)
    func everyOrientationComesOutUprightAt1200By900(orientation: Int) throws {
        let jpeg = makeJPEG(picture: Self.landscape, orientation: orientation)
        let out = try #require(DecodedImage(try PhotoCrop.croppedJPEG(from: jpeg)))
        #expect(out.width == 1200)
        #expect(out.height == 900)
        #expect(out.typeIdentifier == "public.jpeg")
        #expect(out.orientation == nil || out.orientation == 1)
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

    @Test func landscapeCropRemovesEqualSidesAndKeepsFullHeight() throws {
        let jpeg = makeJPEG(picture: Self.landscape, orientation: 1)
        let out = try #require(DecodedImage(try PhotoCrop.croppedJPEG(from: jpeg)))
        #expect(!out.color(x: 4, y: 450).isClose(to: .magenta))
        #expect(!out.color(x: 1195, y: 450).isClose(to: .magenta))
        #expect(out.color(x: 4, y: 4).isClose(to: .red))
        #expect(out.color(x: 4, y: 895).isClose(to: .blue))
        #expect(out.color(x: 1195, y: 895).isClose(to: .yellow))
    }

    @Test func alreadyFourByThreeIsNotCropped() throws {
        let picture = UprightPicture(width: 800, height: 600, band: 40)
        let out = try #require(
            DecodedImage(try PhotoCrop.croppedJPEG(from: makeJPEG(picture: picture, orientation: 1))))
        #expect(out.width == 1200)
        #expect(out.height == 900)
        #expect(out.color(x: 10, y: 450).isClose(to: .magenta))
        #expect(out.color(x: 1190, y: 450).isClose(to: .magenta))
    }

    @Test func nonJPEGSourceIsAccepted() throws {
        let out = try #require(DecodedImage(try PhotoCrop.croppedJPEG(from: makePNG(picture: Self.landscape))))
        #expect(out.width == 1200)
        #expect(out.height == 900)
        #expect(out.typeIdentifier == "public.jpeg")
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
        let jpeg = makeJPEG(picture: UprightPicture(width: size.0, height: size.1, band: 0), orientation: 1)
        #expect(throws: PhotoError.imageTooSmall) {
            try PhotoCrop.croppedJPEG(from: jpeg)
        }
    }

    @Test func smallestAcceptedImageIsFourByThree() throws {
        let jpeg = makeJPEG(picture: UprightPicture(width: 4, height: 3, band: 0), orientation: 1)
        let out = try #require(DecodedImage(try PhotoCrop.croppedJPEG(from: jpeg)))
        #expect(out.width == 1200)
        #expect(out.height == 900)
    }
}

struct PhotoStoreTests {
    static let picture = UprightPicture(width: 1600, height: 1000, band: 100)

    func addEntry(_ store: EventStore) throws -> Int64 {
        try store.database.write { db in
            var entry = EntryRecord(
                racerName: "Test Racer", carName: "Test Car", carNumber: 1, levelID: nil,
                class: .open, bodyType: .wood)
            try entry.insert(db)
            return try #require(entry.id)
        }
    }

    func photos(_ store: EventStore) throws -> [PhotoRecord] {
        try store.database.read { try PhotoRecord.fetchAll($0) }
    }

    func files(in store: EventStore) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: store.photosFolder.path).sorted()
    }

    @Test func savesOriginalCropAndRow() throws {
        try withStore { store in
            let entry = try addEntry(store)
            let jpeg = makeJPEG(picture: Self.picture, orientation: 6)
            let saved = try store.savePhoto(entryID: entry, imageData: jpeg, takenAt: at(1_800_000_000_000_001))

            #expect(saved.entryID == entry)
            #expect(saved.originalFile == "photos/\(entry)-original.jpg")
            #expect(saved.cropFile == "photos/\(entry)-4x3.jpg")
            #expect(saved.takenAt == at(1_800_000_000_000_001))
            #expect(try photos(store) == [saved])

            let original = try Data(contentsOf: store.folder.appendingPathComponent(saved.originalFile))
            #expect(original == jpeg)
            let crop = try Data(contentsOf: store.folder.appendingPathComponent(try #require(saved.cropFile)))
            let decoded = try #require(DecodedImage(crop))
            #expect(decoded.width == 1200)
            #expect(decoded.height == 900)
        }
    }

    @Test func takenAtIsOptional() throws {
        try withStore { store in
            let entry = try addEntry(store)
            let saved = try store.savePhoto(entryID: entry, imageData: makeJPEG(picture: Self.picture, orientation: 1))
            #expect(saved.takenAt == nil)
            #expect(try photos(store).first?.takenAt == nil)
        }
    }

    @Test func nonJPEGOriginalKeepsItsBytesAndItsOwnExtension() throws {
        try withStore { store in
            let entry = try addEntry(store)
            let png = makePNG(picture: Self.picture)
            let saved = try store.savePhoto(entryID: entry, imageData: png)
            #expect(saved.originalFile == "photos/\(entry)-original.png")
            #expect(try Data(contentsOf: store.folder.appendingPathComponent(saved.originalFile)) == png)
            let cropFile = try #require(saved.cropFile)
            let crop = try Data(contentsOf: store.folder.appendingPathComponent(cropFile))
            #expect(try #require(DecodedImage(crop)).typeIdentifier == "public.jpeg")
        }
    }

    @Test func retakeReplacesTheRowAndTheFiles() throws {
        try withStore { store in
            let entry = try addEntry(store)
            let first = try store.savePhoto(entryID: entry, imageData: makePNG(picture: Self.picture), takenAt: at(1))
            let secondData = makeJPEG(picture: Self.picture, orientation: 3)
            let second = try store.savePhoto(entryID: entry, imageData: secondData, takenAt: at(2))

            #expect(second.id == first.id)
            #expect(try photos(store) == [second])
            #expect(second.originalFile == "photos/\(entry)-original.jpg")
            #expect(try Data(contentsOf: store.folder.appendingPathComponent(second.originalFile)) == secondData)
            #expect(try files(in: store) == ["\(entry)-4x3.jpg", "\(entry)-original.jpg"])
        }
    }

    @Test func eachEntryGetsItsOwnPhoto() throws {
        try withStore { store in
            let a = try addEntry(store)
            let b = try store.database.write { db -> Int64 in
                var entry = EntryRecord(
                    racerName: "Other", carName: "Car", carNumber: 2, levelID: nil, class: .open,
                    bodyType: .printed)
                try entry.insert(db)
                return try #require(entry.id)
            }
            let jpeg = makeJPEG(picture: Self.picture, orientation: 1)
            try store.savePhoto(entryID: a, imageData: jpeg)
            try store.savePhoto(entryID: b, imageData: jpeg)
            #expect(try photos(store).map(\.entryID).sorted() == [a, b].sorted())
            #expect(try files(in: store).count == 4)
        }
    }

    @Test func unknownEntryThrowsAndWritesNothing() throws {
        try withStore { store in
            #expect(throws: PhotoError.entryNotFound(99)) {
                try store.savePhoto(entryID: 99, imageData: makeJPEG(picture: Self.picture, orientation: 1))
            }
            let rows = try photos(store)
            let names = try files(in: store)
            #expect(rows.isEmpty)
            #expect(names.isEmpty)
        }
    }

    @Test func undecodableDataThrowsAndWritesNothing() throws {
        try withStore { store in
            let entry = try addEntry(store)
            #expect(throws: PhotoError.unreadableImage) {
                try store.savePhoto(entryID: entry, imageData: Data("nope".utf8))
            }
            #expect(try photos(store).isEmpty)
            #expect(try files(in: store).isEmpty)
        }
    }

    @Test func failedRetakeKeepsThePreviousPhoto() throws {
        try withStore { store in
            let entry = try addEntry(store)
            let jpeg = makeJPEG(picture: Self.picture, orientation: 1)
            let first = try store.savePhoto(entryID: entry, imageData: jpeg)
            #expect(throws: PhotoError.unreadableImage) {
                try store.savePhoto(entryID: entry, imageData: Data("nope".utf8))
            }
            #expect(try photos(store) == [first])
            #expect(try Data(contentsOf: store.folder.appendingPathComponent(first.originalFile)) == jpeg)
            #expect(try files(in: store) == ["\(entry)-4x3.jpg", "\(entry)-original.jpg"])
        }
    }
}
