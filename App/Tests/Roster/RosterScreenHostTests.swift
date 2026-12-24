import AppKit
import DerbyCore
import DerbyEngine
import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class RosterScreenHostTests: XCTestCase {
    private struct Harness {
        let model: RosterModel
        let navigation: AppNavigation
        let registry: DepartureRegistry
        let coordinator: ExitDelegateCoordinator
        let window: NSWindow
        let originalDelegate: StubWindowDelegate
        let hosting: NSHostingView<AnyView>

        func removeScreen() {
            hosting.rootView = AnyView(EmptyView())
        }
    }

    private func details(_ racer: String) -> EntryDetails {
        EntryDetails(
            racerName: racer, carName: "Rocket", levelID: LevelID(1), class: .official,
            bodyType: .wood)
    }

    private func turnRunLoop() {
        RunLoop.current.run(mode: .default, before: Date())
    }

    private func turn() async {
        for _ in 0..<8 {
            await Task.yield()
            turnRunLoop()
        }
    }

    private func settle(until condition: () -> Bool = { false }) async {
        for _ in 0..<60 {
            if condition() { return }
            for window in NSApp.windows {
                window.contentView?.layoutSubtreeIfNeeded()
                window.contentView?.displayIfNeeded()
            }
            await turn()
        }
    }

    private func host(_ f: SettingsFixture) async -> Harness {
        let model = RosterModel(engine: f.engine)
        let navigation = AppNavigation()
        navigation.selection = .roster
        let registry = DepartureRegistry()
        let coordinator = ExitDelegateCoordinator(
            appSlot: FakeAppSlot(), replyToTermination: { _ in }, closeWindow: { _ in })
        let size = CGSize(width: 1200, height: 900)
        let root = RosterScreen(model: model, navigation: navigation)
            .environment(\.departureRegistry, registry)
            .environment(\.exitCoordinator, coordinator)
            .frame(width: size.width, height: size.height)
        let window = NSWindow(
            contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: size),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let original = StubWindowDelegate()
        window.delegate = original
        let hosting = NSHostingView(rootView: AnyView(root))
        window.contentView = hosting
        window.makeKeyAndOrderFront(nil)
        await settle(until: { coordinator.registrationCount == 1 })
        return Harness(
            model: model, navigation: navigation, registry: registry, coordinator: coordinator,
            window: window, originalDelegate: original, hosting: hosting)
    }

    private func buttons(in view: NSView) -> [NSButton] {
        (view as? NSButton).map { [$0] } ?? view.subviews.flatMap(buttons)
    }

    private func alertButtons(_ window: NSWindow) -> [NSButton] {
        window.attachedSheet?.contentView.map(buttons) ?? []
    }

    private func awaitAlert(_ h: Harness) async {
        await settle(until: { !alertButtons(h.window).isEmpty })
    }

    private func click(_ title: String, _ h: Harness) async throws {
        let button = try XCTUnwrap(alertButtons(h.window).first { $0.title == title })
        button.performClick(nil)
        await settle(until: { h.window.attachedSheet == nil })
    }

    private func twoCars(_ f: SettingsFixture) throws -> (EntryID, EntryID) {
        (
            try f.engine.addEntry(details("Ann"), carNumber: 1),
            try f.engine.addEntry(details("Bo"), carNumber: 2)
        )
    }

    func testSwitchingRowsWithEditsShowsSaveDiscardCancelAndEachChoiceActs() async throws {
        try await withSettingsFixture { f in
            let (first, second) = try twoCars(f)
            let h = await host(f)
            h.model.edit(first)
            h.model.draft.weight = "4.50"
            h.model.edit(second)
            await awaitAlert(h)
            XCTAssertEqual(alertButtons(h.window).map(\.title).sorted(), ["Cancel", "Discard", "Save"])

            try await click("Cancel", h)
            XCTAssertEqual(h.model.draft.entryID, first)
            XCTAssertEqual(h.model.draft.weight, "4.50")
            XCTAssertNil(h.model.pendingChange)

            h.model.edit(second)
            await awaitAlert(h)
            try await click("Save", h)
            await settle(until: { h.model.draft.entryID == second })
            XCTAssertEqual(f.engine.snapshot.roster.first { $0.id == first }?.weight, Weight(hundredths: 450))
            XCTAssertEqual(h.model.draft.entryID, second)

            h.model.draft.weight = "3.00"
            h.model.edit(first)
            await awaitAlert(h)
            try await click("Discard", h)
            XCTAssertEqual(h.model.draft.entryID, first)
            XCTAssertNil(f.engine.snapshot.roster.first { $0.id == second }?.weight)
        }
    }

    func testTheSidebarStaysOnTheRosterUntilTheDecisionIsMade() async throws {
        try await withSettingsFixture { f in
            _ = try twoCars(f)
            let h = await host(f)
            h.navigation.selection = .schedule
            XCTAssertEqual(h.navigation.selection, .schedule)
            h.navigation.selection = .roster
            h.model.draft.racerName = "Pat"
            h.navigation.selection = .schedule
            XCTAssertEqual(h.navigation.selection, .roster)
            await awaitAlert(h)
            try await click("Cancel", h)
            XCTAssertEqual(h.navigation.selection, .roster)
            XCTAssertEqual(h.model.draft.racerName, "Pat")

            h.navigation.selection = .judging
            await awaitAlert(h)
            try await click("Discard", h)
            XCTAssertEqual(h.navigation.selection, .judging)
        }
    }

    func testSavingFromTheDepartureAlertPersistsThenLeaves() async throws {
        try await withSettingsFixture { f in
            let h = await host(f)
            h.model.draft.carNumber = "7"
            h.model.draft.racerName = "Pat"
            h.navigation.selection = .schedule
            await awaitAlert(h)
            try await click("Save", h)
            await settle(until: { h.navigation.selection == .schedule })
            XCTAssertEqual(h.navigation.selection, .schedule)
            XCTAssertEqual(f.engine.snapshot.roster.map(\.racerName), ["Pat"])
        }
    }

    func testTheScreenGuardsItsWindowWhileItIsShownAndReleasesItWhenItGoes() async throws {
        try await withSettingsFixture { f in
            let h = await host(f)
            XCTAssertEqual(h.coordinator.registrationCount, 1)
            h.model.draft.racerName = "Pat"
            XCTAssertEqual(h.window.delegate?.windowShouldClose?(h.window), false)
            XCTAssertEqual(h.model.pendingChange, .leave)
            await awaitAlert(h)
            try await click("Cancel", h)

            h.removeScreen()
            await settle(until: { h.coordinator.registrationCount == 0 })
            XCTAssertEqual(h.coordinator.registrationCount, 0)
            XCTAssertIdentical(h.window.delegate, h.originalDelegate)
        }
    }

    func testTheScreenRegistersWithTheSessionGateWhileShown() async throws {
        try await withSettingsFixture { f in
            let h = await host(f)
            XCTAssertFalse(h.registry.isDirty)
            h.model.draft.racerName = "Pat"
            XCTAssertTrue(h.registry.isDirty)
            var proceeded = false
            h.registry.requestDeparture { proceeded = true }
            XCTAssertEqual(h.model.pendingChange, .leave)
            await awaitAlert(h)
            try await click("Discard", h)
            XCTAssertTrue(proceeded)

            h.model.draft.racerName = "Again"
            h.removeScreen()
            await settle(until: { !h.registry.isDirty })
            XCTAssertFalse(h.registry.isDirty)
        }
    }

    func testAbandoningTheScreenReleasesItsModel() async throws {
        try await withSettingsFixture { f in
            weak var weakModel: RosterModel?
            var coordinator: ExitDelegateCoordinator?
            do {
                let h = await host(f)
                weakModel = h.model
                coordinator = h.coordinator
                h.removeScreen()
            }
            await settle(until: { coordinator?.registrationCount == 0 })
            await turn()
            XCTAssertNil(weakModel)
        }
    }
}
