import AppKit
import DerbyCore
import DerbyEngine
import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class RosterFormHostTests: XCTestCase {
    private let size = CGSize(width: 520, height: 1100)

    private func details(_ racer: String) -> EntryDetails {
        EntryDetails(
            racerName: racer, carName: "Rocket", levelID: LevelID(1), class: .official, bodyType: .wood)
    }

    func testReturnInTheCarNumberFieldLoadsTheMatchingRacerAndFocusesTheirWeight() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details("Ann"), carNumber: 5)
            let model = RosterModel(engine: f.engine)
            await HostedWindow.with(RosterFormView(model: model), size: size, styleMask: [.titled], isKey: true) {
                hosted in
                model.draft.carNumber = "5"
                await hosted.settle()
                hosted.window.makeFirstResponder(hosted.textField(labelled: "Car number"))
                await hosted.settle()
                XCTAssertNotNil(hosted.focusedTextField, "the number field should be editing")

                hosted.pressReturn()
                await waitUntil("the matching racer to load") { model.draft.entryID == id }
                await waitPolling("focus to move to the weight field") {
                    hosted.focusedTextField != nil
                        && hosted.focusedTextField === hosted.textField(labelled: "Weight in ounces")
                }
            }
        }
    }

    func testReturnOnAnUnusedCarNumberKeepsTheNumberAndFocusesTheRacerName() async throws {
        try await withSettingsFixture { f in
            _ = try f.engine.addEntry(details("Ann"), carNumber: 5)
            let model = RosterModel(engine: f.engine)
            await HostedWindow.with(RosterFormView(model: model), size: size, styleMask: [.titled], isKey: true) {
                hosted in
                model.draft.carNumber = "99"
                await hosted.settle()
                hosted.window.makeFirstResponder(hosted.textField(labelled: "Car number"))
                await hosted.settle()

                hosted.pressReturn()
                await waitPolling("focus to move to the racer name field") {
                    hosted.focusedTextField != nil
                        && hosted.focusedTextField === hosted.textField(labelled: "Racer name")
                }
                XCTAssertNil(model.draft.entryID)
                XCTAssertEqual(model.draft.carNumber, "99")
            }
        }
    }
}
