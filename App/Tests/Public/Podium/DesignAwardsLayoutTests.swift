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

    func testCardsMatchTheMockupAt1920By1080() {
        XCTAssertEqual(DesignAwardsLayout.cardWidth, 880)
        XCTAssertEqual(DesignAwardsLayout.sideMargin, 64)
        XCTAssertEqual(
            DesignAwardsLayout.columns * DesignAwardsLayout.cardWidth
                + (DesignAwardsLayout.columns - 1) * DesignAwardsLayout.gridSpacing
                + 2 * DesignAwardsLayout.sideMargin, 1920)
        let cards = DesignAwardsLayout.cards(awards(4), photos: Set((1...4).map(EntryID.init)))
        XCTAssertEqual(cards[0].photo, PhotoSize(fittingWidth: 400))
        XCTAssertEqual(cards[0].photo?.height, 300)
        XCTAssertEqual(cards[0].textWidth, 384)
        XCTAssertEqual(cards[0].height, 364)
        XCTAssertEqual(DesignAwardsLayout.gridHeight(cards), 760)
    }

    func testAvailableHeightIsWhatTheHeaderAndPaddingLeave() {
        XCTAssertEqual(
            DesignAwardsLayout.availableHeight,
            1080 - SceneHeaderLayout.height - 2 * DesignAwardsLayout.verticalPadding)
        XCTAssertEqual(DesignAwardsLayout.availableHeight, 872)
    }

    func testEveryAwardTitleFitsTheTextBesideAPhoto() {
        let cards = DesignAwardsLayout.cards(awards(1), photos: [EntryID(1)])
        for award in DesignAward.allCases {
            let title = award.title.uppercased()
            let width = CondensedFont.measuredWidth(of: title, size: 40) + Int((1.2 * Double(title.count)).rounded(.up))
            XCTAssertLessThanOrEqual(width, cards[0].textWidth, title)
        }
    }

    func testPhotoTallerThanTheTextGrowsTheCard() {
        let with = DesignAwardsLayout.cards(awards(1), photos: [EntryID(1)])[0]
        let without = DesignAwardsLayout.cards(awards(1), photos: [])[0]
        XCTAssertGreaterThanOrEqual(with.height, without.height)
        XCTAssertGreaterThanOrEqual(with.height, with.photo!.height + 2 * DesignAwardsLayout.cardPadding)
    }
}
