import AppKit
import DerbyCore
import DerbyEngine
import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class SceneNativeLayoutTests: XCTestCase {
    private func fittingSize<V: View>(_ view: V, width: Int) -> CGSize {
        NSHostingView(rootView: view.frame(width: CGFloat(width))).fittingSize
    }

    private func card(racer: String, number: Int?) -> UpNextModel.Card {
        UpNextModel.Card(
            lane: 1, entry: EntryID(1), racerName: racer, carName: "Sasquatch Express",
            carNumberText: number.map { "#\($0)" }, showsPhoto: true)
    }

    func testUpNextInfoFitsBelowThePhotoForShortAndLongNames() {
        let room = CGFloat(UpNextLayout.cardHeight - UpNextLayout.photoHeight)
        for racer in ["Dexter F.", "Bartholomew Montgomery-Featherstonehaugh III"] {
            let size = fittingSize(UpNextCardInfo(card: card(racer: racer, number: 24)), width: UpNextLayout.cardWidth)
            XCTAssertLessThanOrEqual(size.height, room, racer)
            XCTAssertGreaterThan(size.height, room * 2 / 3, racer)
        }
    }

    func testUpNextInfoFitsWithoutANumber() {
        let size = fittingSize(
            UpNextCardInfo(card: card(racer: "Dexter F.", number: nil)), width: UpNextLayout.cardWidth)
        XCTAssertLessThanOrEqual(size.height, CGFloat(UpNextLayout.cardHeight - UpNextLayout.photoHeight))
    }

    func testWelcomeColumnFitsTheSlideWithLogoTitleAndThreeTimes() {
        let model = WelcomeModel(
            title: "Worthy Derby", troopLine: "Troop TX-2456 presents",
            rows: [
                .init(label: "Check-in & inspection", time: "8:30 AM"), .init(label: "Racing begins", time: "10:00 AM"),
                .init(label: "Awards", time: "2:00 PM"),
            ], slides: [EntryID(1)])
        let logo = NSImage(size: NSSize(width: 400, height: 400))
        let size = fittingSize(
            WelcomeTextColumn(model: model, logo: logo),
            width: WelcomeLayout.leftWidth - WelcomeLayout.leftLeading - WelcomeLayout.leftTrailing)
        XCTAssertLessThanOrEqual(size.height, CGFloat(1080 - 2 * WelcomeLayout.verticalPadding))
        XCTAssertGreaterThan(size.height, 600)
    }

    func testWelcomeCaptionFitsBelowThePhoto() {
        let size = fittingSize(
            WelcomeCaptionView(caption: .init(racer: "Dexter F.", car: "Night Owl")), width: WelcomeLayout.panelWidth)
        XCTAssertLessThanOrEqual(size.height, CGFloat(WelcomeLayout.captionHeight))
        XCTAssertEqual(WelcomeLayout.captionHeight, (WelcomeLayout.panelHeight - WelcomeLayout.photoSize.height) / 2)
    }

    func testNowRacingFooterNamesNeverShrinkBelowTheNameFloor() {
        XCTAssertGreaterThanOrEqual(NameSize.nowRacingStrip, PublicFit.minimumNameSize)
        let box = NowRacingLayout.stripNameBoxWidth(titleWidth: 420, racerCount: 4, numberWidth: 70)
        XCTAssertGreaterThan(box, 0)
        let fit = PublicFit.name(baseSize: NameSize.nowRacingStrip, naturalWidth: 5000, boxWidth: box)
        XCTAssertGreaterThanOrEqual(fit.size, PublicFit.minimumNameSize)
        XCTAssertTrue(fit.truncates)
    }

    func testNowRacingFooterFitsItsHeightAndWidthWithFourLongNames() {
        let racers = (1...4).map {
            NowRacingModel.Racer(name: "Bartholomew Montgomery-Featherstonehaugh \($0)", carNumber: "2\($0)")
        }
        let size = fittingSize(
            NowRacingStrip(upcoming: .heat(name: "Heat 8", racers: racers)), width: 1920)
        XCTAssertLessThanOrEqual(size.height, CGFloat(NowRacingLayout.stripHeight))
        XCTAssertLessThanOrEqual(size.width, 1920)
    }
}
