import SwiftUI
import XCTest

@testable import DerbyApp

/// Optional legibility diagnostic: confirms text recognition can read key labels from a rendering.
/// Results depend on the macOS version, so it runs only on request (`DERBY_VISUAL_QA_OCR=1`).
@MainActor
final class TextRecognitionDiagnosticTests: XCTestCase {
    func testRecognitionReadsAPickersSelectedOption() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DERBY_VISUAL_QA_OCR"] == "1", "optional OCR diagnostic")
        let view = TargetPicker(
            title: "Lanes", selection: .constant(3), options: (2...4).map { TargetOption($0, "\($0) lanes") })
        let size = CGSize(width: 240, height: 80)
        let text = try await TextRecognition.visibleText(of: view.frame(width: size.width), size: size)
        XCTAssertTrue(text.contains { $0.contains("3 lanes") }, "\(text)")
    }
}
