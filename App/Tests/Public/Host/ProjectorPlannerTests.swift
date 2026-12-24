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
        open: Bool = true, remembered: String? = nil, _ screens: [ProjectorScreen]? = nil,
        mirroring: Bool = false
    ) -> ProjectorPlan {
        ProjectorPlanner.plan(
            isOpen: open, remembered: remembered, screens: screens ?? [laptop, projector],
            isMirroring: mirroring)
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

    func testEveryWarningTellsTheOperatorWhatToDo() {
        XCTAssertTrue(ProjectorWarning.displayLost.message.contains("Racing continues"))
        XCTAssertTrue(ProjectorWarning.mirrored.message.contains("extended"))
        XCTAssertTrue(ProjectorWarning.noDisplay.message.contains("Connect"))
    }
}
