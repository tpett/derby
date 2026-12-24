import DerbyCore
import XCTest

@testable import DerbyApp

final class DesignAwardsLayoutTests: XCTestCase {
    private func awards(_ count: Int) -> [DecidedAward] {
        (1...count).map { DecidedAward(title: "Award \($0)", winner: EntryID(Int64($0))) }
    }

    func testPhotoIsFourByThreeAndTakesRoomFromTheText() {
        let cards = DesignAwardsLayout.cards(awards(1), photos: [EntryID(1)])
        let photo = cards[0].photo!
        XCTAssertEqual(photo.width * 3, photo.height * 4)
        XCTAssertEqual(
            cards[0].textWidth,
            DesignAwardsLayout.cardWidth - 2 * DesignAwardsLayout.cardPadding - photo.width
                - DesignAwardsLayout.photoGap)
    }

    func testWithoutAPhotoTheTextUsesTheWholeCard() {
        let cards = DesignAwardsLayout.cards(awards(1), photos: [])
        XCTAssertNil(cards[0].photo)
        XCTAssertEqual(cards[0].textWidth, DesignAwardsLayout.cardWidth - 2 * DesignAwardsLayout.cardPadding)
    }

    func testEveryAwardCountFitsWithAndWithoutPhotos() {
        for count in 1...4 {
            for photos in [Set<EntryID>(), Set((1...Int64(count)).map(EntryID.init))] {
                let cards = DesignAwardsLayout.cards(awards(count), photos: photos)
                XCTAssertLessThanOrEqual(DesignAwardsLayout.gridHeight(cards), DesignAwardsLayout.availableHeight)
            }
        }
    }

    func testTextBoxKeepsRoomForTheMinimumNameSize() {
        let cards = DesignAwardsLayout.cards(awards(4), photos: Set((1...4).map(EntryID.init)))
        XCTAssertTrue(cards.allSatisfy { $0.textWidth > 0 })
        XCTAssertGreaterThanOrEqual(DesignAwardsLayout.captionSize, PublicFit.minimumLabelSize)
        XCTAssertGreaterThanOrEqual(NameSize.designAwards, PublicFit.minimumNameSize)
    }

    func testPhotoTallerThanTheTextGrowsTheCard() {
        let with = DesignAwardsLayout.cards(awards(1), photos: [EntryID(1)])[0]
        let without = DesignAwardsLayout.cards(awards(1), photos: [])[0]
        XCTAssertGreaterThanOrEqual(with.height, without.height)
        XCTAssertGreaterThanOrEqual(with.height, with.photo!.height + 2 * DesignAwardsLayout.cardPadding)
    }
}
