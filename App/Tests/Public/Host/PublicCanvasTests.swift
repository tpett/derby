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
