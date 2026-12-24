import DerbyCore
import XCTest

@testable import DerbyApp

final class FilePhotoProviderTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("photos-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
    }

    private func write(_ name: String, _ bytes: [UInt8]) throws -> URL {
        let url = root.appendingPathComponent(name)
        try Data(bytes).write(to: url)
        return url
    }

    func testAPhotoIsAvailableOnlyWhenItsFileCanBeRead() throws {
        let good = try write("1.jpg", [1, 2, 3])
        let missing = root.appendingPathComponent("gone.jpg")
        let provider = FilePhotoProvider(urls: [EntryID(1): good, EntryID(2): missing])
        XCTAssertTrue(provider.hasPhoto(for: EntryID(1)))
        XCTAssertFalse(provider.hasPhoto(for: EntryID(2)))
        XCTAssertFalse(provider.hasPhoto(for: EntryID(3)))
        XCTAssertNil(provider.photoData(for: EntryID(2)))
        XCTAssertNil(provider.photoData(for: EntryID(3)))
    }

    func testReadsTheBytesAndKeepsServingThemAfterTheFileIsGone() throws {
        let url = try write("1.jpg", [9, 8, 7])
        let provider = FilePhotoProvider(urls: [EntryID(1): url])
        XCTAssertEqual(provider.photoData(for: EntryID(1)), Data([9, 8, 7]))
        try FileManager.default.removeItem(at: url)
        XCTAssertEqual(provider.photoData(for: EntryID(1)), Data([9, 8, 7]))
    }

    func testAChangedCropFileIsReadFresh() throws {
        let first = try write("a.jpg", [1])
        let second = try write("b.jpg", [2])
        let provider = FilePhotoProvider(urls: [EntryID(1): first])
        XCTAssertEqual(provider.photoData(for: EntryID(1)), Data([1]))
        provider.update(urls: [EntryID(1): second])
        XCTAssertEqual(provider.photoData(for: EntryID(1)), Data([2]))
    }
}
