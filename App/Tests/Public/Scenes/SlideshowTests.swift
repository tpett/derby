import DerbyCore
import XCTest

@testable import DerbyApp

final class SlideshowTests: XCTestCase {
    private func ids(_ count: Int) -> [EntryID] { (1...count).map { EntryID(Int64($0)) } }

    func testEachSlideLastsSixSeconds() {
        XCTAssertEqual(Slideshow.secondsPerSlide, 6)
        XCTAssertEqual([0, 5, 6, 11, 12, 600].map(Slideshow.slide(atElapsedSeconds:)), [0, 0, 1, 1, 2, 100])
    }

    func testNegativeElapsedStaysOnTheFirstSlide() {
        XCTAssertEqual(Slideshow.slide(atElapsedSeconds: -4), 0)
    }

    func testEveryPassShowsEachCarExactlyOnce() {
        let show = Slideshow(entries: ids(7), seed: 42)
        for pass in 0..<5 {
            let seen = (0..<7).compactMap { show.entry(atSlide: pass * 7 + $0) }
            XCTAssertEqual(Set(seen), Set(ids(7)))
            XCTAssertEqual(seen.count, 7)
        }
    }

    func testOrderIsRandomButRepeatableForASeed() {
        let a = Slideshow(entries: ids(12), seed: 1)
        let b = Slideshow(entries: ids(12), seed: 1)
        let c = Slideshow(entries: ids(12), seed: 2)
        let first = (0..<12).map { a.entry(atSlide: $0) }
        XCTAssertEqual(first, (0..<12).map { b.entry(atSlide: $0) })
        XCTAssertNotEqual(first, (0..<12).map { c.entry(atSlide: $0) })
        XCTAssertNotEqual(first.compactMap { $0 }, ids(12))
    }

    func testInputOrderDoesNotChangeTheShow() {
        let a = Slideshow(entries: ids(9), seed: 5)
        let b = Slideshow(entries: ids(9).reversed(), seed: 5)
        XCTAssertEqual((0..<30).map { a.entry(atSlide: $0) }, (0..<30).map { b.entry(atSlide: $0) })
    }

    func testPassesDiffer() {
        let show = Slideshow(entries: ids(10), seed: 3)
        XCTAssertNotEqual((0..<10).map { show.entry(atSlide: $0) }, (10..<20).map { show.entry(atSlide: $0) })
    }

    func testNeverRepeatsACarBackToBackAcrossPasses() {
        for seed in UInt64(0)..<200 {
            let show = Slideshow(entries: ids(3), seed: seed)
            let order = (0..<60).compactMap { show.entry(atSlide: $0) }
            for pair in zip(order, order.dropFirst()) { XCTAssertNotEqual(pair.0, pair.1, "seed \(seed)") }
        }
    }

    func testOneCarRepeatsItself() {
        let show = Slideshow(entries: ids(1), seed: 9)
        XCTAssertEqual((0..<4).map { show.entry(atSlide: $0) }, Array(repeating: EntryID(1), count: 4))
    }

    func testNoCarsHasNoSlides() {
        XCTAssertNil(Slideshow(entries: [], seed: 1).entry(atSlide: 0))
    }

    func testDuplicateEntriesShowOnce() {
        let show = Slideshow(entries: [EntryID(1), EntryID(1), EntryID(2)], seed: 1)
        XCTAssertEqual(Set((0..<2).compactMap { show.entry(atSlide: $0) }), [EntryID(1), EntryID(2)])
    }

    func testPhotoFitsTheWidthOfThePanelAtFourByThree() {
        let photo = WelcomeLayout.photoSize
        XCTAssertEqual(photo.width, WelcomeLayout.panelWidth)
        XCTAssertEqual(photo.width * 3, photo.height * 4)
        XCTAssertLessThan(photo.height, WelcomeLayout.panelHeight)
    }

    func testLabelsAreAtLeastTwentyFourPoints() {
        XCTAssertGreaterThanOrEqual(WelcomeLayout.troopSize, PublicFit.minimumLabelSize)
        XCTAssertGreaterThanOrEqual(WelcomeLayout.carCaptionSize, PublicFit.minimumLabelSize)
        XCTAssertGreaterThanOrEqual(WelcomeLayout.rowLabelSize, PublicFit.minimumLabelSize)
        XCTAssertGreaterThanOrEqual(NameSize.welcome, PublicFit.minimumNameSize)
    }
}
