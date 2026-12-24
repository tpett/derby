import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class SidebarRowTargetTests: XCTestCase {
    func testEverySidebarRowIsAtLeast44PointsTall() async {
        let sidebar = EventSidebar(
            navigation: AppNavigation(), branding: EventBranding(title: "Synthetic Derby", logoURL: nil))
        let rows = await InteractiveRegions.tableRows(sidebar, size: CGSize(width: 248, height: 700))
        XCTAssertEqual(rows.count, SidebarScreen.allCases.count, "\(rows)")
        for row in rows {
            XCTAssertGreaterThanOrEqual(row.frame.height, 44, "\(row)")
        }
    }
}
