import CoreGraphics
import DerbyCore
import DerbyEngine
import DerbyStore
import XCTest

@testable import DerbyApp

@MainActor
final class ProjectorPanelModelTests: XCTestCase {
    private let laptop = ProjectorScreen(
        uuid: "AAA", name: "Built-in", frame: CGRect(x: 0, y: 0, width: 1512, height: 982), isMain: true)
    private let projector = ProjectorScreen(
        uuid: "BBB", name: "Epson", frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080), isMain: false)

    private struct HostRig {
        var host: ProjectorHost
        var environment: FakeEnvironment
        var driver: FakeDriver
    }

    private func hostRig(_ screens: [ProjectorScreen], remembered: String? = nil) -> HostRig {
        let storage = MemoryProjectorStorage()
        if let remembered { storage.values[ProjectorDisplayStore.key] = remembered }
        let environment = FakeEnvironment(screens)
        let driver = FakeDriver()
        let host = ProjectorHost(
            environment: environment, store: ProjectorDisplayStore(storage: storage), sleep: FakeSleep(),
            driver: driver)
        return HostRig(host: host, environment: environment, driver: driver)
    }

    private func panel(_ r: ControllerRig, _ host: HostRig? = nil) -> ProjectorPanelModel {
        ProjectorPanelModel(engine: r.engine, display: r.controller, host: (host ?? hostRig([laptop])).host)
    }

    private func button(_ model: ProjectorPanelModel, _ kind: ProjectorSceneKind) throws -> ProjectorSceneButton {
        try XCTUnwrap(model.buttons.first { $0.kind == kind })
    }

    func testOneButtonPerSceneInPanelOrder() async throws {
        try await withSettingsFixture { f in
            let model = panel(try ControllerRig(f))
            XCTAssertEqual(
                model.buttons.map(\.title),
                ["Now Racing", "Heat Result", "Up Next", "Standings", "Welcome", "Podium", "Design Awards"])
        }
    }

    func testTheCurrentSceneButtonIsFlaggedAndFollowsPicks() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            let model = panel(r)
            XCTAssertEqual(model.buttons.filter(\.isCurrent).map(\.kind), [.welcome])
            await r.model.stageNext()
            r.deliver()
            XCTAssertEqual(model.buttons.filter(\.isCurrent).map(\.kind), [.nowRacing])
            model.show(try button(model, .upNext))
            XCTAssertEqual(model.buttons.filter(\.isCurrent).map(\.kind), [.upNext])
        }
    }

    func testPlainButtonsPickTheirSceneAndCarryNoGroupMenu() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            let model = panel(r)
            let up = try button(model, .upNext)
            XCTAssertTrue(up.choices.isEmpty)
            XCTAssertEqual(model.show(up), .shown)
            XCTAssertEqual(r.controller.scene, .upNext)
        }
    }

    func testHeatResultWaitsForAnAcceptedHeat() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            let model = panel(r)
            XCTAssertNotNil(try button(model, .heatResult).blocker)
            await r.model.stageAndAccept()
            XCTAssertNil(try button(model, .heatResult).blocker)
        }
    }

    func testStandingsOfferAllLevelsEachLevelAndOpenClassWhateverTheGrouping() async throws {
        try await withSettingsFixture { f in
            let name = try XCTUnwrap(f.engine.snapshot.levels.first { $0.id == LevelID(1) }).name
            let model = panel(try ControllerRig(f))
            XCTAssertEqual(
                try button(model, .standings).choices.map(\.scene),
                [.standings(.allLevels), .standings(.level(LevelID(1))), .standings(.open)])
            XCTAssertEqual(try button(model, .standings).choices.map(\.title), ["All levels", name, "Open class"])
        }
    }

    func testSeparateGroupingOffersEachEnabledLevelByName() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f, levels: [1, 2], separate: true)
            let names = Dictionary(uniqueKeysWithValues: f.engine.snapshot.levels.map { ($0.id!, $0.name) })
            let model = panel(r)
            let standings = try button(model, .standings)
            XCTAssertEqual(
                Array(standings.choices.prefix(3).map(\.scene)),
                [.standings(.allLevels), .standings(.level(LevelID(1))), .standings(.level(LevelID(2)))])
            XCTAssertEqual(
                Array(standings.choices.dropFirst().prefix(2).map(\.title)), [names[LevelID(1)]!, names[LevelID(2)]!])
            XCTAssertEqual(
                Array(try button(model, .podium).choices.prefix(2).map(\.scene)),
                [.podium(.level(LevelID(1))), .podium(.level(LevelID(2)))])
        }
    }

    func testAGroupedButtonShowsTheFirstGroupUntilItsSceneIsCurrent() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f, levels: [1, 2], separate: true)
            let model = panel(r)
            model.show(try button(model, .standings))
            XCTAssertEqual(r.controller.scene, .standings(.allLevels))
            model.show(
                try XCTUnwrap(
                    try button(model, .standings).choices.first { $0.scene == .standings(.level(LevelID(2))) }))
            model.show(try button(model, .upNext))
            model.show(try button(model, .standings))
            XCTAssertEqual(r.controller.scene, .standings(.allLevels))
            model.show(
                try XCTUnwrap(
                    try button(model, .standings).choices.first { $0.scene == .standings(.level(LevelID(2))) }))
            XCTAssertEqual(try button(model, .standings).sceneToShow, .standings(.level(LevelID(2))))
            XCTAssertEqual(
                try button(model, .standings).choices.filter(\.isCurrent).map(\.scene),
                [.standings(.level(LevelID(2)))])
        }
    }

    func testPickingAPodiumWithATieAsksFirst() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            await r.raceEveryHeat(tied: true)
            r.deliver()
            let model = panel(r)
            let podium = try XCTUnwrap(try button(model, .podium).choices.first)
            guard case .needsConfirmation? = model.show(podium) else {
                return XCTFail("a tied podium should ask before it shows")
            }
            XCTAssertNotEqual(r.controller.scene, podium.scene)
            XCTAssertNotNil(r.controller.pendingPick)
        }
    }

    func testDesignAwardsListEachGroupAndAskWhileAwardsAreUndecided() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            let model = panel(r)
            let awards = try button(model, .designAwards)
            XCTAssertNil(awards.blocker)
            XCTAssertFalse(awards.choices.isEmpty)
            guard case .needsConfirmation? = model.show(awards) else {
                return XCTFail("undecided awards should ask before they show")
            }
        }
    }

    func testEveryButtonIsUnavailableWithoutAPublicDisplay() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            let model = ProjectorPanelModel(engine: r.engine, display: nil, host: nil)
            XCTAssertTrue(model.buttons.allSatisfy { $0.blocker != nil })
        }
    }

    func testAutoShowIsTheEventSettingAndSurvivesAReload() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            let model = panel(r)
            XCTAssertTrue(model.autoShowResult)
            model.setAutoShowResult(false)
            XCTAssertFalse(model.autoShowResult)
            try f.engine.reload()
            XCTAssertFalse(f.engine.snapshot.settings.autoShowResult)
            model.setAutoShowResult(true)
            try f.engine.reload()
            XCTAssertTrue(f.engine.snapshot.settings.autoShowResult)
        }
    }

    func testWindowStatusFollowsTheHost() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            let h = hostRig([laptop, projector])
            let model = panel(r, h)
            XCTAssertEqual(model.windowStatus, ProjectorStatus(text: "Public screen closed", tone: .neutral))
            model.toggleWindow()
            XCTAssertEqual(model.windowStatus, ProjectorStatus(text: "Public screen open on Epson", tone: .good))
            model.toggleTestPattern()
            XCTAssertEqual(
                model.windowStatus,
                ProjectorStatus(text: "Public screen open on Epson, showing the test pattern", tone: .good))
            h.environment.current = [laptop]
            h.host.screensChanged()
            XCTAssertEqual(
                model.windowStatus,
                ProjectorStatus(text: "Public screen hidden: the display is disconnected", tone: .warning))
            h.environment.current = [laptop, projector]
            h.environment.mirroring = true
            h.host.screensChanged()
            XCTAssertEqual(
                model.windowStatus,
                ProjectorStatus(text: "Public screen hidden: the displays are mirrored", tone: .warning))
        }
    }

    func testNoExternalDisplayIsReportedWhenOpening() async throws {
        try await withSettingsFixture { f in
            let model = panel(try ControllerRig(f), hostRig([laptop]))
            model.toggleWindow()
            XCTAssertEqual(
                model.windowStatus,
                ProjectorStatus(text: "Public screen hidden: no projector display was found", tone: .warning))
        }
    }

    func testHeaderLineNamesTheSceneAndTheWindow() async throws {
        try await withSettingsFixture { f in
            let model = panel(try ControllerRig(f))
            XCTAssertEqual(model.headerLine, "Projector: Welcome · Public screen closed")
        }
    }

    func testOpenCloseAndTestPatternControls() async throws {
        try await withSettingsFixture { f in
            let h = hostRig([laptop, projector])
            let model = panel(try ControllerRig(f), h)
            XCTAssertEqual(model.windowToggleTitle, "Open public screen")
            XCTAssertEqual(model.testPatternTitle, "Show test pattern")
            XCTAssertNotNil(model.testPatternBlocker)
            model.toggleWindow()
            XCTAssertTrue(h.host.isOpen)
            XCTAssertEqual(model.windowToggleTitle, "Close public screen")
            XCTAssertNil(model.testPatternBlocker)
            model.toggleTestPattern()
            XCTAssertTrue(h.host.showsTestPattern)
            XCTAssertEqual(model.testPatternTitle, "Hide test pattern")
            model.toggleWindow()
            XCTAssertFalse(h.host.isOpen)
            XCTAssertFalse(h.host.showsTestPattern)
        }
    }

    func testDisplayChoicesMarkTheChosenScreenAndChoosingRemembersIt() async throws {
        try await withSettingsFixture { f in
            let h = hostRig([laptop, projector], remembered: "AAA")
            let model = panel(try ControllerRig(f), h)
            XCTAssertEqual(model.displayChoices.map(\.title), ["Built-in (this Mac)", "Epson"])
            XCTAssertEqual(model.displayChoices.filter(\.isChosen).map(\.uuid), ["AAA"])
            XCTAssertEqual(model.displayTitle, "Built-in (this Mac)")
            model.chooseDisplay("BBB")
            XCTAssertEqual(h.host.chosenUUID, "BBB")
            XCTAssertEqual(model.displayTitle, "Epson")
        }
    }

    func testARememberedDisplayThatIsGoneIsNamedAsSuch() async throws {
        try await withSettingsFixture { f in
            let model = panel(try ControllerRig(f), hostRig([laptop], remembered: "BBB"))
            XCTAssertEqual(model.displayTitle, "Remembered display is not connected")
            XCTAssertTrue(model.displayChoices.allSatisfy { !$0.isChosen })
        }
    }

    func testNothingRememberedAsksForAChoice() async throws {
        try await withSettingsFixture { f in
            let model = panel(try ControllerRig(f), hostRig([laptop, projector]))
            XCTAssertEqual(model.displayTitle, "First external display")
        }
    }

    func testAReconnectedDisplayGetsAVisibleUseButtonThatRemembersIt() async throws {
        try await withSettingsFixture { f in
            let host = hostRig([laptop, projector])
            host.host.open()
            let returned = ProjectorScreen(uuid: "NEW", name: "Epson", frame: projector.frame, isMain: false)
            host.environment.current = [laptop, returned]
            host.host.screensChanged()
            let model = panel(try ControllerRig(f), host)
            let action = try XCTUnwrap(model.warningAction)
            XCTAssertEqual(action.title, "Use \u{201C}Epson\u{201D}")
            action.perform()
            XCTAssertEqual(host.driver.calls.last, .show("NEW", returned.frame))
            XCTAssertNil(model.warningAction)
        }
    }

    func testOtherWarningsOfferNoButton() async throws {
        try await withSettingsFixture { f in
            let host = hostRig([laptop])
            host.host.open()
            XCTAssertNil(panel(try ControllerRig(f), host).warningAction)
        }
    }
}

@MainActor
final class ProjectorSequenceSettingsTests: XCTestCase {
    private func model(_ f: SettingsFixture) throws -> ProjectorPanelModel {
        ProjectorPanelModel(engine: f.engine, display: nil, host: nil)
    }

    private func reopened(_ f: SettingsFixture) throws -> Settings {
        try RaceEngine(store: f.store, clock: { Timestamp(microsecondsSinceEpoch: 9_000) }).snapshot.settings
    }

    func testShowPhotosPersistsAndIsAudited() async throws {
        try await withSettingsFixture { f in
            let panel = try model(f)
            XCTAssertTrue(panel.showPhotos)
            let before = try f.auditCount()
            panel.setShowPhotos(false)
            XCTAssertFalse(panel.showPhotos)
            XCTAssertFalse(try reopened(f).showPhotos)
            XCTAssertEqual(try f.auditCount(), before + 1)
        }
    }

    func testDurationsPersistAcrossReopen() async throws {
        try await withSettingsFixture { f in
            let panel = try model(f)
            panel.setSeconds(.resultSeconds, " 35 ")
            panel.setSeconds(.standingsSeconds, "8")
            let stored = try reopened(f)
            XCTAssertEqual(stored.resultSeconds, 35)
            XCTAssertEqual(stored.standingsSeconds, 8)
            XCTAssertEqual(panel.secondsText(.resultSeconds), "35")
            XCTAssertNil(panel.message(for: .resultSeconds))
        }
    }

    func testInvalidDurationsKeepTheDraftExplainAndDoNotMutate() async throws {
        try await withSettingsFixture { f in
            let panel = try model(f)
            let before = f.engine.snapshot.settings
            let audit = try f.auditCount()
            for text in ["", "abc", "0", "-3", "601", "1.5"] {
                panel.setSeconds(.resultSeconds, text)
                XCTAssertEqual(panel.secondsText(.resultSeconds), text)
                XCTAssertEqual(panel.message(for: .resultSeconds), "Enter a whole number of seconds from 1 to 600.")
                XCTAssertNil(panel.message(for: .standingsSeconds))
            }
            XCTAssertEqual(f.engine.snapshot.settings, before)
            XCTAssertEqual(try reopened(f), before)
            XCTAssertEqual(try f.auditCount(), audit)
            panel.setSeconds(.resultSeconds, "12")
            XCTAssertNil(panel.message(for: .resultSeconds))
            XCTAssertEqual(f.engine.snapshot.settings.resultSeconds, 12)
        }
    }

    func testDigitsWithLeadingZerosAndPastedSpacesAreAcceptedOverflowIsNot() async throws {
        try await withSettingsFixture { f in
            let panel = try model(f)
            panel.setSeconds(.resultSeconds, "007")
            XCTAssertEqual(f.engine.snapshot.settings.resultSeconds, 7)
            XCTAssertEqual(panel.secondsText(.resultSeconds), "7")
            panel.setSeconds(.standingsSeconds, " 12 ")
            XCTAssertEqual(f.engine.snapshot.settings.standingsSeconds, 12)
            panel.setSeconds(.resultSeconds, "99999999999999999999")
            XCTAssertEqual(panel.secondsText(.resultSeconds), "99999999999999999999")
            XCTAssertNotNil(panel.message(for: .resultSeconds))
            XCTAssertEqual(f.engine.snapshot.settings.resultSeconds, 7)
        }
    }

    func testPublicSequenceUsesTheChangedTimes() async throws {
        try await withSettingsFixture { f in
            let r = try ControllerRig(f)
            let panel = try model(f)
            panel.setSeconds(.resultSeconds, "7")
            panel.setSeconds(.standingsSeconds, "9")
            await r.model.stageAndAccept()
            r.deliver()
            XCTAssertEqual(r.controller.scene, .heatResult)
            r.clock.advance(seconds: 6)
            r.controller.tick()
            XCTAssertEqual(r.controller.scene, .heatResult)
            r.clock.advance(seconds: 1)
            r.controller.tick()
            guard case .standings = r.controller.scene else { return XCTFail("\(r.controller.scene)") }
            r.clock.advance(seconds: 8)
            r.controller.tick()
            guard case .standings = r.controller.scene else { return XCTFail("\(r.controller.scene)") }
            r.clock.advance(seconds: 1)
            r.controller.tick()
            XCTAssertEqual(r.controller.scene, .upNext)
        }
    }
}
