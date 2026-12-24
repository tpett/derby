import DerbyCore
import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class UpNextNoPhotoTests: XCTestCase {
    private let cardSize = CGSize(width: UpNextLayout.cardWidth, height: UpNextLayout.cardHeight)

    private func card(racer: String?, showsPhoto: Bool) -> UpNextModel.Card {
        UpNextModel.Card(
            lane: 2, entry: racer == nil ? nil : EntryID(1), racerName: racer, carName: "Sasquatch Express",
            carNumberText: racer == nil ? nil : "#24", showsPhoto: showsPhoto)
    }

    /// Frames of the card's text, as rendered inside the card's own box.
    private func text(_ card: UpNextModel.Card) async -> [String: CGRect] {
        let regions = await InteractiveRegions.measure(
            UpNextCardInfo(card: card).frame(width: cardSize.width, height: cardSize.height, alignment: .top),
            size: cardSize, roles: [.staticText])
        return Dictionary(regions.map { ($0.label, $0.frame) }, uniquingKeysWith: { first, _ in first })
    }

    func testAPhotoFreeNameGetsMoreThanTheNarrowPhotoCardBox() async {
        let name = "Maren Ashworth"
        let withPhoto = await text(card(racer: name, showsPhoto: true))
        let without = await text(card(racer: name, showsPhoto: false))
        let narrow = try? XCTUnwrap(withPhoto[name])
        let roomy = try? XCTUnwrap(without[name])
        XCTAssertGreaterThan(roomy?.width ?? 0, (narrow?.width ?? 0) + 100)
    }

    func testALongPhotoFreeNameWrapsToASecondLineInsideTheCard() async {
        let name = "Bartholomew Montgomery-Featherstonehaugh"
        let withPhoto = await text(card(racer: name, showsPhoto: true))
        let without = await text(card(racer: name, showsPhoto: false))
        let single = withPhoto[name]?.height ?? 0
        let wrapped = without[name]
        XCTAssertGreaterThan(wrapped?.height ?? 0, single * 3 / 2, "two lines of name")
        for frame in without.values {
            XCTAssertLessThanOrEqual(frame.height, cardSize.height)
        }
        let contentHeight = NSHostingView(
            rootView: UpNextCardInfo(card: card(racer: name, showsPhoto: false)).frame(width: cardSize.width)
        ).fittingSize.height
        XCTAssertLessThanOrEqual(contentHeight, cardSize.height)
    }

    func testAnEmptyLaneStillFitsTheCard() async {
        let frames = await text(card(racer: nil, showsPhoto: false))
        XCTAssertNotNil(frames["Empty lane"])
        let height = NSHostingView(
            rootView: UpNextCardInfo(card: card(racer: nil, showsPhoto: false)).frame(width: cardSize.width)
        ).fittingSize.height
        XCTAssertLessThanOrEqual(height, cardSize.height)
    }
}
