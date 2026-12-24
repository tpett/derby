import DerbyCore
import XCTest

@testable import DerbyApp

final class PhotoAvailabilityTests: XCTestCase {
    private let provider = InMemoryPhotoProvider(photos: [EntryID(1): Data([1]), EntryID(3): Data([3])])
    private let ids = [EntryID(1), EntryID(2), EntryID(3)]

    func testOnlyCarsWithAPhotoShowOneWhenTheSettingIsOn() {
        XCTAssertEqual(
            PhotoAvailability.shown(entries: ids, showPhotos: true, provider: provider), [EntryID(1), EntryID(3)])
    }

    func testNoPhotoShowsWhenTheSettingIsOff() {
        XCTAssertEqual(PhotoAvailability.shown(entries: ids, showPhotos: false, provider: provider), [])
    }

    func testNoCarsNoPhotos() {
        XCTAssertEqual(PhotoAvailability.shown(entries: [], showPhotos: true, provider: provider), [])
    }
}
