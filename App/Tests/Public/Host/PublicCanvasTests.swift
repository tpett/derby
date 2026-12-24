import CoreGraphics
import XCTest

@testable import DerbyApp

final class PublicCanvasTests: XCTestCase {
    func testAnExactMatchIsUnscaledWithNoBars() {
        let fit = PublicCanvas.fit(in: CGSize(width: 1920, height: 1080))
        XCTAssertEqual(fit.scale, 1)
        XCTAssertEqual(fit.origin, .zero)
    }

    func testA4KDisplayScalesUp() {
        XCTAssertEqual(PublicCanvas.fit(in: CGSize(width: 3840, height: 2160)).scale, 2)
    }

    func testATallerDisplayLettersboxesVertically() {
        let fit = PublicCanvas.fit(in: CGSize(width: 1280, height: 1024))
        XCTAssertEqual(fit.scale, 1280 / 1920, accuracy: 1e-9)
        XCTAssertEqual(fit.origin.x, 0, accuracy: 1e-9)
        XCTAssertEqual(fit.origin.y, (1024 - 1080 * 1280 / 1920) / 2, accuracy: 1e-9)
    }

    func testAWiderDisplayPillarboxesHorizontally() {
        let fit = PublicCanvas.fit(in: CGSize(width: 2560, height: 1080))
        XCTAssertEqual(fit.scale, 1)
        XCTAssertEqual(fit.origin, CGPoint(x: 320, y: 0))
    }

    func testA720pDisplayScalesDownWithNoBars() {
        let fit = PublicCanvas.fit(in: CGSize(width: 1280, height: 720))
        XCTAssertEqual(fit.scale, 2.0 / 3.0, accuracy: 1e-9)
        XCTAssertEqual(fit.origin.x, 0, accuracy: 1e-9)
        XCTAssertEqual(fit.origin.y, 0, accuracy: 1e-9)
    }

    func testA16x10DisplayBarsTopAndBottomAndStaysInsideTheScreen() {
        let size = CGSize(width: 3840, height: 2400)
        let fit = PublicCanvas.fit(in: size)
        XCTAssertEqual(fit.scale, 2)
        XCTAssertEqual(fit.origin, CGPoint(x: 0, y: 120))
        XCTAssertLessThanOrEqual(PublicCanvas.size.height * fit.scale + 2 * fit.origin.y, size.height)
    }

    func testAnUltrawideDisplayPillarboxesEvenlyAtItsOwnScale() {
        let fit = PublicCanvas.fit(in: CGSize(width: 3840, height: 1600))
        XCTAssertEqual(fit.scale, 1600.0 / 1080.0, accuracy: 1e-9)
        XCTAssertEqual(fit.origin.x, (3840 - 1920 * 1600.0 / 1080.0) / 2, accuracy: 1e-9)
        XCTAssertEqual(fit.origin.y, 0, accuracy: 1e-9)
    }

    func testAnEmptyWindowDoesNotProduceANonFiniteScale() {
        XCTAssertEqual(PublicCanvas.fit(in: .zero).scale, 0)
    }
}

final class SceneFadeTests: XCTestCase {
    func testFadesBrieflyAndSkipsTheFadeUnderReduceMotion() {
        XCTAssertEqual(SceneFade.duration(reduceMotion: false), 0.4)
        XCTAssertNil(SceneFade.duration(reduceMotion: true))
    }
}

final class TestPatternLayoutTests: XCTestCase {
    func testTheSafeAreaIsInsetFivePercentOnEveryEdge() {
        XCTAssertEqual(TestPatternLayout.safeArea, CGRect(x: 96, y: 54, width: 1728, height: 972))
    }

    func testThereIsOneSwatchPerLaneInTheSceneLaneColors() {
        XCTAssertEqual(TestPatternLayout.laneColors(laneCount: 4), (1...4).map(SceneLane.color(forLane:)))
        XCTAssertEqual(TestPatternLayout.laneColors(laneCount: 6).count, 6)
    }

    func testSampleTextAndLabelsStayAtOrAboveTheMinimumSizes() {
        XCTAssertGreaterThanOrEqual(TestPatternLayout.labelSize, PublicFit.minimumLabelSize)
        XCTAssertGreaterThanOrEqual(TestPatternLayout.sampleNameSize, PublicFit.minimumNameSize)
    }
}

final class TestPatternCaptionTests: XCTestCase {
    private func screen(_ width: CGFloat, _ height: CGFloat, scale: CGFloat = 1, name: String = "Living Room TV")
        -> ProjectorScreen
    {
        ProjectorScreen(
            uuid: "AAA", name: name, frame: CGRect(x: 0, y: 0, width: width, height: height), isMain: false,
            scale: scale)
    }

    func testNamesTheDisplayAndItsSizeInPointsAndPixels() {
        let lines = TestPatternLayout.displayLines(for: screen(1920, 1080))
        XCTAssertEqual(lines.name, "Living Room TV")
        XCTAssertEqual(lines.detail, "1920 × 1080 points at 1x = 1920 × 1080 backing pixels · scenes drawn at 100%")
    }

    func testAScaledDisplayReportsItsPixelSizeAndTheSceneScale() {
        let lines = TestPatternLayout.displayLines(for: screen(1920, 1080, scale: 2))
        XCTAssertEqual(lines.detail, "1920 × 1080 points at 2x = 3840 × 2160 backing pixels · scenes drawn at 100%")
        XCTAssertTrue(TestPatternLayout.displayLines(for: screen(1280, 720)).detail.hasSuffix("scenes drawn at 67%"))
    }
}
