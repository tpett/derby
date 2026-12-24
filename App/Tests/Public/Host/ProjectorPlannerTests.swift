import CoreGraphics
import XCTest

@testable import DerbyApp

final class ProjectorPlannerTests: XCTestCase {
    private let laptop = ProjectorScreen(
        uuid: "AAA", name: "Built-in", frame: CGRect(x: 0, y: 0, width: 1512, height: 982), isMain: true)
    private let projector = ProjectorScreen(
        uuid: "BBB", name: "Projector", frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080), isMain: false)
    private let other = ProjectorScreen(
        uuid: "CCC", name: "Other", frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080), isMain: false)

    private func plan(
        open: Bool = true, remembered: String? = nil, look: ProjectorDisplayLook? = nil,
        _ screens: [ProjectorScreen]? = nil, mirroring: Bool = false
    ) -> ProjectorPlan {
        ProjectorPlanner.plan(
            isOpen: open, remembered: remembered, rememberedLook: look, screens: screens ?? [laptop, projector],
            isMirroring: mirroring)
    }

    private let airplayLook = ProjectorDisplayLook(name: "AirPlay TV", size: CGSize(width: 1920, height: 1080))

    private func airplay(uuid: String, name: String = "AirPlay TV", size: CGSize = CGSize(width: 1920, height: 1080))
        -> ProjectorScreen
    {
        ProjectorScreen(
            uuid: uuid, name: name, frame: CGRect(origin: CGPoint(x: 1512, y: 0), size: size), isMain: false)
    }

    func testAClosedWindowHasNothingToShowOrWarn() {
        XCTAssertEqual(plan(open: false, remembered: "BBB"), .closed)
    }

    func testTheRememberedDisplayIsFoundByUUIDNotPosition() {
        let result = plan(remembered: "CCC", [other, laptop, projector])
        XCTAssertEqual(result, .show(screen: other, frame: other.frame))
    }

    func testUUIDsMatchIgnoringCaseAndWhitespace() {
        XCTAssertEqual(ProjectorScreen.normalized(" bb-1f \n"), "BB-1F")
        let lower = ProjectorScreen(uuid: "bbb", name: "P", frame: projector.frame, isMain: false)
        XCTAssertEqual(plan(remembered: " BBB ", [laptop, lower]), .show(screen: lower, frame: lower.frame))
    }

    func testNothingRememberedUsesTheFirstDisplayThatIsNotTheLaptop() {
        XCTAssertEqual(plan([laptop, projector, other]), .show(screen: projector, frame: projector.frame))
    }

    func testALostRememberedDisplayHidesTheWindowInsteadOfMovingToAnotherScreen() {
        XCTAssertEqual(plan(remembered: "BBB", [laptop, other]), .hidden(.displayLost))
    }

    func testTheLaptopIsNeverAFallback() {
        XCTAssertEqual(plan([laptop]), .hidden(.noDisplay))
        XCTAssertEqual(plan(remembered: "AAA", [laptop]), .show(screen: laptop, frame: laptop.frame))
    }

    func testMirroringHidesTheWindowEvenWhenTheDisplayIsListed() {
        XCTAssertEqual(plan(remembered: "BBB", mirroring: true), .hidden(.mirrored))
    }

    func testTheFrameIsTheWholeScreenRoundedOutwardWithNegativeOriginsKept() {
        let fractional = ProjectorScreen(
            uuid: "DDD", name: "F", frame: CGRect(x: -1920.4, y: -10.6, width: 1920.2, height: 1080.2),
            isMain: false)
        XCTAssertEqual(
            ProjectorPlanner.frame(for: fractional), CGRect(x: -1921, y: -11, width: 1921, height: 1081))
    }

    func testRepositioningIsSkippedWhenTheWindowAlreadyHasTheFrame() {
        let target = ProjectorPlan.show(screen: projector, frame: projector.frame)
        XCTAssertNil(ProjectorPlanner.repositioning(windowFrame: projector.frame, for: target))
        XCTAssertEqual(
            ProjectorPlanner.repositioning(windowFrame: CGRect(x: 0, y: 0, width: 800, height: 600), for: target),
            projector.frame)
        XCTAssertEqual(ProjectorPlanner.repositioning(windowFrame: nil, for: target), projector.frame)
        XCTAssertNil(ProjectorPlanner.repositioning(windowFrame: nil, for: .hidden(.displayLost)))
    }

    func testAReconnectedDisplayWithANewUUIDIsOfferedNotSilentlyUsedOrSentToTheLaptop() {
        let returned = airplay(uuid: "NEW")
        XCTAssertEqual(
            plan(remembered: "OLD", look: airplayLook, [laptop, returned]),
            .hidden(.displayIdentityChanged(returned)))
    }

    func testTheUUIDMatchWinsOverANameAndSizeMatch() {
        let same = airplay(uuid: "OLD")
        let lookalike = airplay(uuid: "NEW")
        XCTAssertEqual(
            plan(remembered: "OLD", look: airplayLook, [laptop, lookalike, same]),
            .show(screen: same, frame: same.frame))
    }

    func testNoOfferWhenTheNameOrTheSizeDiffers() {
        let renamed = airplay(uuid: "NEW", name: "Living Room")
        let resized = airplay(uuid: "NEW", size: CGSize(width: 1280, height: 720))
        XCTAssertEqual(plan(remembered: "OLD", look: airplayLook, [laptop, renamed]), .hidden(.displayLost))
        XCTAssertEqual(plan(remembered: "OLD", look: airplayLook, [laptop, resized]), .hidden(.displayLost))
    }

    func testNoOfferWhenTwoDisplaysLookIdentical() {
        XCTAssertEqual(
            plan(remembered: "OLD", look: airplayLook, [laptop, airplay(uuid: "N1"), airplay(uuid: "N2")]),
            .hidden(.displayLost))
    }

    func testTheLaptopIsNeverOfferedAsTheReturnedDisplay() {
        let look = ProjectorDisplayLook(name: "Built-in", size: laptop.frame.size)
        XCTAssertEqual(plan(remembered: "OLD", look: look, [laptop]), .hidden(.displayLost))
    }

    func testNoOfferWithoutARememberedLook() {
        XCTAssertEqual(plan(remembered: "OLD", [laptop, airplay(uuid: "NEW")]), .hidden(.displayLost))
    }

    func testTheIdentityWarningNamesTheDisplayAndEveryWarningHasATitle() {
        let message = ProjectorWarning.displayIdentityChanged(airplay(uuid: "NEW")).message
        XCTAssertTrue(message.contains("AirPlay TV"))
        XCTAssertTrue(ProjectorWarning.displayLost.title.localizedCaseInsensitiveContains("disconnected"))
        XCTAssertFalse(ProjectorWarning.noDisplay.title.isEmpty)
        XCTAssertFalse(ProjectorWarning.mirrored.title.isEmpty)
    }

    func testEveryWarningTellsTheOperatorWhatToDo() {
        XCTAssertTrue(ProjectorWarning.displayLost.message.contains("Racing continues"))
        XCTAssertTrue(ProjectorWarning.mirrored.message.contains("extended"))
        XCTAssertTrue(ProjectorWarning.noDisplay.message.contains("Connect"))
    }
}
