import DerbyCore
import DerbyEngine
import DerbyStore
import XCTest

@testable import DerbyApp

@MainActor
final class SettingsModelTests: XCTestCase {
    private func model(_ f: SettingsFixture, backup: [BackupWarning] = []) -> SettingsModel {
        SettingsModel(engine: f.engine, assessBackup: { _ in backup })
    }

    func testDraftsStartFromTheStoredEvent() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            XCTAssertEqual(m.title, "Worthy Derby")
            XCTAssertEqual(m.troopLine, "Troop TX-2456")
            XCTAssertEqual(m.weightLimit, "5.00")
            XCTAssertEqual(m.awardsPerLevel, "3")
            XCTAssertEqual(m.finalistsPerLevel, "1")
            XCTAssertEqual(m.standingsTopN, "")
            XCTAssertEqual(m.backupFolder, "")
            XCTAssertEqual(m.status, .saved)
        }
    }

    func testCommittingTheTitleStoresTheTrimmedText() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            m.title = "  Spring Derby "
            m.commit(.title)
            XCTAssertEqual(f.engine.snapshot.event.title, "Spring Derby")
            XCTAssertEqual(m.title, "Spring Derby")
            XCTAssertNil(m.errors[.title])
        }
    }

    func testClearingTheTitleReturnsToTheDefault() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            m.title = "Spring Derby"
            m.commit(.title)
            m.title = "   "
            m.commit(.title)
            XCTAssertEqual(m.title, "Worthy Derby")
        }
    }

    func testATitleOverFortyCharactersIsRefusedAndNothingIsWritten() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            let before = try f.auditCount()
            m.title = String(repeating: "x", count: 41)
            m.commit(.title)
            XCTAssertEqual(m.errors[.title], "Use 40 characters or fewer.")
            XCTAssertEqual(m.status, .needsAttention(1))
            XCTAssertEqual(f.engine.snapshot.event.title, "Worthy Derby")
            XCTAssertEqual(try f.auditCount(), before)
            XCTAssertEqual(m.title, String(repeating: "x", count: 41))
        }
    }

    func testAFixedFieldClearsItsError() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            m.title = String(repeating: "x", count: 41)
            m.commit(.title)
            m.title = "Fine"
            m.commit(.title)
            XCTAssertNil(m.errors[.title])
            XCTAssertEqual(m.status, .saved)
        }
    }

    func testTroopLineClearsToHiddenAndRefusesLongText() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            m.troopLine = ""
            m.commit(.troopLine)
            XCTAssertNil(f.engine.snapshot.event.troopLine)
            m.troopLine = String(repeating: "t", count: 41)
            m.commit(.troopLine)
            XCTAssertEqual(m.errors[.troopLine], "Use 40 characters or fewer.")
            XCTAssertNil(f.engine.snapshot.event.troopLine)
        }
    }

    func testWeightLimitIsStoredInHundredths() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            m.weightLimit = "4.07"
            m.commit(.setting(.weightLimit))
            XCTAssertEqual(f.engine.snapshot.settings.weightLimit, Weight(hundredths: 407))
            XCTAssertEqual(m.weightLimit, "4.07")
        }
    }

    func testBadWeightTextIsRefusedAndKeepsTheStoredValue() async throws {
        for text in ["", "abc", "-1", "4.0.1", "99999999999999999999"] {
            try await withSettingsFixture { f in
                let m = model(f)
                let before = try f.auditCount()
                m.weightLimit = text
                m.commit(.setting(.weightLimit))
                XCTAssertEqual(
                    m.errors[.setting(.weightLimit)], "Enter a weight such as 5.00.", text)
                XCTAssertEqual(f.engine.snapshot.settings.weightLimit, Weight(hundredths: 500))
                XCTAssertEqual(try f.auditCount(), before)
            }
        }
    }

    func testAwardsAndFinalistsAcceptOneToThree() async throws {
        for value in 1...3 {
            try await withSettingsFixture { f in
                let m = model(f)
                m.awardsPerLevel = String(value)
                m.commit(.setting(.awardsPerLevel))
                m.finalistsPerLevel = String(value)
                m.commit(.setting(.finalistsPerLevel))
                XCTAssertEqual(f.engine.snapshot.settings.awardsPerLevel, value)
                XCTAssertEqual(f.engine.snapshot.settings.finalistsPerLevel, value)
                XCTAssertEqual(m.status, .saved)
            }
        }
    }

    func testAwardsAndFinalistsRefuseOtherValues() async throws {
        for text in ["0", "4", "-1", "x", "", "2.5"] {
            try await withSettingsFixture { f in
                let m = model(f)
                m.awardsPerLevel = text
                m.commit(.setting(.awardsPerLevel))
                m.finalistsPerLevel = text
                m.commit(.setting(.finalistsPerLevel))
                XCTAssertEqual(m.errors[.setting(.awardsPerLevel)], "Enter 1, 2 or 3.", text)
                XCTAssertEqual(m.errors[.setting(.finalistsPerLevel)], "Enter 1, 2 or 3.", text)
                XCTAssertEqual(f.engine.snapshot.settings.awardsPerLevel, 3)
                XCTAssertEqual(f.engine.snapshot.settings.finalistsPerLevel, 1)
            }
        }
    }

    func testTopNBlankShowsEveryoneAndANumberLimitsTheList() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            m.standingsTopN = "5"
            m.commit(.setting(.standingsTopN))
            XCTAssertEqual(f.engine.snapshot.settings.standingsTopN, 5)
            m.standingsTopN = " "
            m.commit(.setting(.standingsTopN))
            XCTAssertNil(f.engine.snapshot.settings.standingsTopN)
        }
    }

    func testTopNRefusesZeroAndText() async throws {
        for text in ["0", "-3", "many"] {
            try await withSettingsFixture { f in
                let m = model(f)
                m.standingsTopN = text
                m.commit(.setting(.standingsTopN))
                XCTAssertEqual(
                    m.errors[.setting(.standingsTopN)], "Enter a whole number of 1 or more.", text)
                XCTAssertNil(f.engine.snapshot.settings.standingsTopN)
            }
        }
    }

    func testTogglesSaveAtOnce() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            m.edit(.stageAndArm) { $0.stageAndArm = true }
            m.edit(.championEnabled) { $0.championEnabled = false }
            XCTAssertTrue(f.engine.snapshot.settings.stageAndArm)
            XCTAssertFalse(f.engine.snapshot.settings.championEnabled)
            XCTAssertEqual(m.status, .saved)
        }
    }

    func testScoringChangeBeforeRacingAppliesWithoutAsking() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            m.edit(.dropSlowest) { $0.dropSlowest = false }
            XCTAssertNil(m.pending)
            XCTAssertFalse(f.engine.snapshot.settings.dropSlowest)
        }
    }

    func testScoringChangeAfterRacingWaitsForConfirmationAndWritesNothing() async throws {
        try await withSettingsFixture { f in
            try f.startRacing()
            let m = model(f)
            let before = try f.auditCount()
            m.edit(.dropSlowest) { $0.dropSlowest = false }
            XCTAssertEqual(m.pending?.scoringFields, [.dropSlowest])
            XCTAssertEqual(m.status, .awaitingConfirmation)
            XCTAssertTrue(f.engine.snapshot.settings.dropSlowest)
            XCTAssertEqual(try f.auditCount(), before)
        }
    }

    func testConfirmingAppliesTheProposal() async throws {
        try await withSettingsFixture { f in
            try f.startRacing()
            let m = model(f)
            m.edit(.dropSlowest) { $0.dropSlowest = false }
            m.confirmPending()
            XCTAssertNil(m.pending)
            XCTAssertFalse(f.engine.snapshot.settings.dropSlowest)
            XCTAssertEqual(m.status, .saved)
        }
    }

    func testCancellingKeepsTheStoredValueAndRestoresTheDraft() async throws {
        try await withSettingsFixture { f in
            try f.startRacing()
            let m = model(f)
            m.weightLimit = "4.50"
            m.commit(.setting(.weightLimit))
            XCTAssertNotNil(m.pending)
            m.cancelPending()
            XCTAssertNil(m.pending)
            XCTAssertEqual(m.weightLimit, "5.00")
            XCTAssertEqual(f.engine.snapshot.settings.weightLimit, Weight(hundredths: 500))
            XCTAssertEqual(m.status, .saved)
        }
    }

    func testEditsAreIgnoredWhileAConfirmationIsPending() async throws {
        try await withSettingsFixture { f in
            try f.startRacing()
            let m = model(f)
            m.edit(.dropSlowest) { $0.dropSlowest = false }
            m.edit(.stageAndArm) { $0.stageAndArm = true }
            XCTAssertFalse(f.engine.snapshot.settings.stageAndArm)
            XCTAssertEqual(m.pending?.scoringFields, [.dropSlowest])
        }
    }

    func testAStaleProposalIsReportedNotApplied() async throws {
        try await withSettingsFixture { f in
            try f.startRacing()
            let m = model(f)
            m.edit(.dropSlowest) { $0.dropSlowest = false }
            try f.engine.updateSettings { $0.stageAndArm = true }
            m.confirmPending()
            XCTAssertTrue(f.engine.snapshot.settings.dropSlowest)
            XCTAssertNil(m.pending)
            XCTAssertEqual(
                m.errors[.setting(.dropSlowest)],
                "Settings changed while you were deciding. Make the change again.")
        }
    }

    func testNonScoringChangeAfterRacingAppliesWithoutAsking() async throws {
        try await withSettingsFixture { f in
            try f.startRacing()
            let m = model(f)
            m.edit(.championEnabled) { $0.championEnabled = false }
            XCTAssertNil(m.pending)
            XCTAssertFalse(f.engine.snapshot.settings.championEnabled)
        }
    }

    func testGroupingIsLockedOnlyAfterRacingStarts() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            XCTAssertNil(m.groupingLockedReason)
            m.edit(.grouping) { $0.grouping = .separate }
            XCTAssertEqual(f.engine.snapshot.settings.grouping, .separate)

            try f.startRacing()
            XCTAssertEqual(m.groupingLockedReason, "Locked once the first heat is accepted.")
            m.edit(.grouping) { $0.grouping = .mixed }
            XCTAssertEqual(f.engine.snapshot.settings.grouping, .separate)
            XCTAssertEqual(
                m.errors[.setting(.grouping)], "Locked once the first heat is accepted.")
        }
    }

    func testOpenClassCannotBeTurnedOffWhileItHasCars() async throws {
        try await withSettingsFixture { f in
            _ = try f.addEntry(number: 1, open: true)
            _ = try f.addEntry(number: 2, open: true)
            let m = model(f)
            m.edit(.openClassEnabled) { $0.openClassEnabled = false }
            XCTAssertTrue(f.engine.snapshot.settings.openClassEnabled)
            XCTAssertEqual(
                m.errors[.setting(.openClassEnabled)],
                "The Open class has 2 cars. Remove them before turning it off.")
        }
    }

    func testOpenClassTurnsOffWhenEmpty() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            m.edit(.openClassEnabled) { $0.openClassEnabled = false }
            XCTAssertFalse(f.engine.snapshot.settings.openClassEnabled)
            XCTAssertNil(m.errors[.setting(.openClassEnabled)])
        }
    }

    func testALevelWithCarsCannotBeTurnedOff() async throws {
        try await withSettingsFixture { f in
            let level = try XCTUnwrap(f.engine.snapshot.levels.first)
            let id = try XCTUnwrap(level.id)
            _ = try f.addEntry(number: 1, level: id.rawValue)
            let m = model(f)
            m.setLevel(id, enabled: false)
            XCTAssertTrue(try XCTUnwrap(f.engine.snapshot.levels.first { $0.id == id }).enabled)
            XCTAssertEqual(
                m.errors[.level(id)],
                "\(level.name) has 1 car. Move or remove it before turning the level off.")
        }
    }

    func testAnEmptyLevelTurnsOffAndBackOn() async throws {
        try await withSettingsFixture { f in
            let id = try XCTUnwrap(f.engine.snapshot.levels.last?.id)
            let m = model(f)
            m.setLevel(id, enabled: false)
            XCTAssertFalse(try XCTUnwrap(f.engine.snapshot.levels.first { $0.id == id }).enabled)
            m.setLevel(id, enabled: true)
            XCTAssertTrue(try XCTUnwrap(f.engine.snapshot.levels.first { $0.id == id }).enabled)
        }
    }

    func testWelcomeTimesArePlainTextAndSaveOneFieldAtATime() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            m.welcomeRacing = "after lunch"
            m.welcomeAwards = String(repeating: "x", count: 41)
            m.commit(.welcomeRacing)
            XCTAssertEqual(f.engine.snapshot.event.welcomeTimes.racing, "after lunch")
            XCTAssertNil(m.errors[.welcomeRacing])
            m.commit(.welcomeAwards)
            XCTAssertEqual(m.errors[.welcomeAwards], "Use 40 characters or fewer.")
            XCTAssertNil(f.engine.snapshot.event.welcomeTimes.awards)
        }
    }

    func testBackupFolderMustBeAFullPath() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            m.backupFolder = "Backups"
            m.commit(.setting(.backupFolder))
            XCTAssertEqual(
                m.errors[.setting(.backupFolder)],
                "Enter a full path, such as /Volumes/Backup.")
            XCTAssertNil(f.engine.snapshot.settings.backupFolder)
        }
    }

    func testBackupFolderSavesAndClears() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            m.backupFolder = " /Volumes/Backup "
            m.commit(.setting(.backupFolder))
            XCTAssertEqual(f.engine.snapshot.settings.backupFolder, "/Volumes/Backup")
            m.backupFolder = ""
            m.commit(.setting(.backupFolder))
            XCTAssertNil(f.engine.snapshot.settings.backupFolder)
        }
    }

    func testBackupWarningsFollowTheAssessmentOfTheSavedFolder() async throws {
        try await withSettingsFixture { f in
            let m = model(f, backup: [.sameDiskAsEvent])
            XCTAssertEqual(m.backupWarnings, [])
            m.backupFolder = "/Users/test/Backups"
            m.commit(.setting(.backupFolder))
            XCTAssertEqual(
                m.backupWarnings,
                ["This folder is on the laptop's own disk. If the laptop fails, the backups go with it."])
            m.backupFolder = ""
            m.commit(.setting(.backupFolder))
            XCTAssertEqual(m.backupWarnings, [])
        }
    }

    func testChoosingALogoCopiesItAndPublishesIt() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            let source = try f.writeFile("mark.png", try f.pngData())
            await m.chooseLogo(source)
            XCTAssertNotNil(f.engine.snapshot.event.logoURL)
            XCTAssertNil(m.errors[.logo])
            XCTAssertEqual(m.preview.logoURL, f.engine.snapshot.event.logoURL)
        }
    }

    func testAFileThatIsNotAPNGIsRefused() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            let source = try f.writeFile("mark.png", Data("not an image".utf8))
            await m.chooseLogo(source)
            XCTAssertNil(f.engine.snapshot.event.logoURL)
            XCTAssertEqual(m.errors[.logo], "The logo must be a PNG file.")
        }
    }

    func testRemovingTheLogoClearsIt() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            await m.chooseLogo(try f.writeFile("mark.png", try f.pngData()))
            m.removeLogo()
            XCTAssertNil(f.engine.snapshot.event.logoURL)
            XCTAssertNil(m.preview.logoURL)
        }
    }

    func testThePreviewFollowsTheDraftsBeforeTheyAreSaved() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            m.title = "Spring Derby"
            m.troopLine = "Troop 1"
            XCTAssertEqual(m.preview.title, "SPRING DERBY")
            XCTAssertEqual(m.preview.troopLine, "TROOP 1 · RACE DAY")
            XCTAssertEqual(f.engine.snapshot.event.title, "Worthy Derby")
        }
    }
}

final class SettingsMessagesTests: XCTestCase {
    func testEveryEngineErrorHasAnOperatorMessage() {
        let errors: [EngineError] = [
            .titleTooLong(length: 41), .troopLineTooLong(length: 41),
            .welcomeTimeTooLong(length: 41), .logoUnreadable, .logoNotPNG, .logoCorrupt,
            .logoTooLarge(bytes: 11_000_000), .logoDimensionsTooLarge(width: 5000, height: 10),
            .invalidSetting(.weightLimit), .settingLockedAfterRacing(.laneCount),
            .openClassHasCars(count: 1), .levelHasCars(LevelID(1), count: 3), .levelNotFound(LevelID(1)),
            .staleProposal,
        ]
        for error in errors {
            XCTAssertFalse(SettingsMessages.message(for: error, levelName: "Hawks").isEmpty, "\(error)")
        }
    }

    func testLogoMessagesNameTheLimit() {
        XCTAssertEqual(
            SettingsMessages.message(for: .logoTooLarge(bytes: 11_000_000), levelName: nil),
            "The logo file is over 10 MB.")
        XCTAssertEqual(
            SettingsMessages.message(
                for: .logoDimensionsTooLarge(width: 5000, height: 10), levelName: nil),
            "The logo is 5000×10 pixels. The limit is 4096×4096.")
        XCTAssertEqual(
            SettingsMessages.message(for: .logoCorrupt, levelName: nil),
            "That PNG is damaged and could not be read.")
    }

    func testCarCountsArePluralised() {
        XCTAssertEqual(
            SettingsMessages.message(for: .levelHasCars(LevelID(1), count: 3), levelName: "Hawks"),
            "Hawks has 3 cars. Move or remove them before turning the level off.")
    }
}

final class BrandingPreviewTests: XCTestCase {
    func testBlankTitleShowsTheDefault() {
        XCTAssertEqual(
            BrandingPreview(title: "  ", troopLine: "", logoURL: nil).title, "WORTHY DERBY")
    }

    func testTitleIsShownInCapitalsAndTrimmed() {
        XCTAssertEqual(
            BrandingPreview(title: " Spring Derby ", troopLine: nil, logoURL: nil).title,
            "SPRING DERBY")
    }

    func testTroopLineGetsTheRaceDaySuffixAndHidesWhenBlank() {
        XCTAssertEqual(
            BrandingPreview(title: "T", troopLine: " Troop 9 ", logoURL: nil).troopLine,
            "TROOP 9 · RACE DAY")
        XCTAssertNil(BrandingPreview(title: "T", troopLine: "  ", logoURL: nil).troopLine)
        XCTAssertNil(BrandingPreview(title: "T", troopLine: nil, logoURL: nil).troopLine)
    }
}

@MainActor
final class EngineAuditProviderTests: XCTestCase {
    func testReadsTheRowsEngineCommandsWrote() async throws {
        try await withSettingsFixture { f in
            try f.engine.setTitle("Spring Derby")
            try f.engine.setTroopLine("Troop 1")
            let provider = EngineAuditProvider(store: f.store)
            let entries = try await provider.auditEntries()
            XCTAssertEqual(entries.map(\.field), ["title", "troop_line"])
            XCTAssertEqual(entries.map(\.new), ["Spring Derby", "Troop 1"])
        }
    }

    func testFeedsTheAuditLogModel() async throws {
        try await withSettingsFixture { f in
            try f.engine.setTitle("Spring Derby")
            let model = AuditLogModel(provider: EngineAuditProvider(store: f.store))
            await model.load()
            XCTAssertEqual(model.state, .loaded)
            XCTAssertEqual(model.groups.count, 1)
        }
    }
}
