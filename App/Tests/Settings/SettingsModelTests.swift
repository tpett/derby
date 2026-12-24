import DerbyCore
import DerbyEngine
import DerbyStore
import XCTest

@testable import DerbyApp

@MainActor
final class SettingsModelTests: XCTestCase {
    private func model(
        _ f: SettingsFixture, backup: [BackupWarning] = [],
        timeout: InMemoryTimerTimeout = InMemoryTimerTimeout()
    ) -> SettingsModel {
        SettingsModel(engine: f.engine, assessBackup: { _ in backup }, timerTimeout: timeout)
    }

    private func logoURL(_ f: SettingsFixture, _ name: String) throws -> URL {
        try f.writeFile(name, try f.pngData())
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
                "This change was based on out-of-date information. Review it and try again.")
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
                ["This folder is on the same disk as this event. One disk failure would lose both."])
            m.backupFolder = ""
            m.commit(.setting(.backupFolder))
            XCTAssertEqual(m.backupWarnings, [])
        }
    }

    func testInternalDiskAndSameDiskAreDifferentWarnings() async throws {
        try await withSettingsFixture { f in
            let m = model(f, backup: [.sameDiskAsEvent, .destinationOnInternalDisk])
            m.backupFolder = "/Users/test/Backups"
            m.commit(.setting(.backupFolder))
            XCTAssertEqual(
                m.backupWarnings,
                [
                    "This folder is on the same disk as this event. One disk failure would lose both.",
                    "This folder is on the laptop's own disk. If the laptop fails, the backups go with it.",
                ])
        }
    }

    func testOnlyTheInternalDiskWarningNamesTheLaptop() async throws {
        try await withSettingsFixture { f in
            let m = model(f, backup: [.destinationOnInternalDisk])
            m.backupFolder = "/Users/test/Backups"
            m.commit(.setting(.backupFolder))
            XCTAssertEqual(
                m.backupWarnings,
                ["This folder is on the laptop's own disk. If the laptop fails, the backups go with it."])
        }
    }

    func testChoosingALogoCopiesItAndPublishesIt() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            let source = try f.writeFile("mark.png", try f.pngData())
            m.startChoosingLogo(source)
            await m.finishLogoChange()
            XCTAssertNotNil(f.engine.snapshot.event.logoURL)
            XCTAssertNil(m.errors[.logo])
            XCTAssertEqual(m.preview.logoURL, f.engine.snapshot.event.logoURL)
        }
    }

    func testAFileThatIsNotAPNGIsRefused() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            let source = try f.writeFile("mark.png", Data("not an image".utf8))
            m.startChoosingLogo(source)
            await m.finishLogoChange()
            XCTAssertNil(f.engine.snapshot.event.logoURL)
            XCTAssertEqual(m.errors[.logo], "The logo must be a PNG file.")
        }
    }

    func testRemovingTheLogoClearsIt() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            m.startChoosingLogo(try f.writeFile("mark.png", try f.pngData()))
            await m.finishLogoChange()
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

extension SettingsModelTests {
    func testLogoChangesAreSerialisedWhileOneIsSaving() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            let first = try logoURL(f, "a.png")
            let second = try logoURL(f, "b.png")
            m.startChoosingLogo(first)
            XCTAssertTrue(m.isChangingLogo)
            m.startChoosingLogo(second)
            m.removeLogo()
            await m.finishLogoChange()
            XCTAssertFalse(m.isChangingLogo)
            let rows = try f.store.auditEntries().filter { $0.field == "logo_file" }
            XCTAssertEqual(rows.count, 1)
            XCTAssertNotNil(f.engine.snapshot.event.logoURL)
        }
    }

    func testRemoveIsIgnoredWhileALogoIsSaving() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            m.startChoosingLogo(try logoURL(f, "a.png"))
            await m.finishLogoChange()
            m.startChoosingLogo(try logoURL(f, "b.png"))
            m.removeLogo()
            await m.finishLogoChange()
            XCTAssertNotNil(f.engine.snapshot.event.logoURL)
        }
    }

    func testCancellingASavingLogoWritesNothingAndShowsNoError() async throws {
        try await withSettingsFixture { f in
            let m = model(f)
            let before = try f.auditCount()
            m.startChoosingLogo(try logoURL(f, "a.png"))
            m.cancelLogoChange()
            await m.finishLogoChange()
            XCTAssertFalse(m.isChangingLogo)
            XCTAssertNil(f.engine.snapshot.event.logoURL)
            XCTAssertNil(m.errors[.logo])
            XCTAssertEqual(try f.auditCount(), before)
        }
    }

    func testTheResultTimeoutStartsFromTheStoredValue() async throws {
        try await withSettingsFixture { f in
            XCTAssertEqual(model(f, timeout: InMemoryTimerTimeout(seconds: 45)).resultTimeout, "45")
        }
    }

    func testTheResultTimeoutSavesAPositiveWholeNumber() async throws {
        try await withSettingsFixture { f in
            let timeout = InMemoryTimerTimeout()
            let m = model(f, timeout: timeout)
            m.resultTimeout = " 60 "
            m.commit(.resultTimeout)
            XCTAssertEqual(timeout.resultTimeoutSeconds, 60)
            XCTAssertEqual(m.resultTimeout, "60")
            XCTAssertEqual(m.status, .saved)
        }
    }

    func testTheResultTimeoutRefusesOtherText() async throws {
        for text in ["0", "-5", "", "soon", "2.5"] {
            try await withSettingsFixture { f in
                let timeout = InMemoryTimerTimeout()
                let m = model(f, timeout: timeout)
                m.resultTimeout = text
                m.commit(.resultTimeout)
                XCTAssertEqual(
                    m.errors[.resultTimeout], "Enter a whole number of seconds, 1 or more.", text)
                XCTAssertEqual(timeout.resultTimeoutSeconds, 30)
                XCTAssertEqual(timeout.writes, 0)
            }
        }
    }

    func testAFailedTimeoutSaveIsReported() async throws {
        try await withSettingsFixture { f in
            let timeout = InMemoryTimerTimeout()
            timeout.failing = true
            let m = model(f, timeout: timeout)
            m.resultTimeout = "40"
            m.commit(.resultTimeout)
            XCTAssertNotNil(m.errors[.resultTimeout])
            XCTAssertEqual(timeout.resultTimeoutSeconds, 30)
        }
    }

    func testSubmitThenBlurWritesOnce() async throws {
        try await withSettingsFixture { f in
            let timeout = InMemoryTimerTimeout()
            let m = model(f, timeout: timeout)
            m.resultTimeout = "40"
            m.commit(.resultTimeout)
            m.commit(.resultTimeout)
            XCTAssertEqual(timeout.writes, 1)
        }
    }

    func testBlurThenDisappearWritesOnce() async throws {
        try await withSettingsFixture { f in
            let timeout = InMemoryTimerTimeout()
            let m = model(f, timeout: timeout)
            m.resultTimeout = "40"
            m.commit(.resultTimeout)
            m.commit(.resultTimeout)
            m.commit(.resultTimeout)
            XCTAssertEqual(timeout.writes, 1)
        }
    }

    func testVisitingAFieldWithoutChangingItWritesNothing() async throws {
        try await withSettingsFixture { f in
            let timeout = InMemoryTimerTimeout()
            let m = model(f, timeout: timeout)
            m.commit(.resultTimeout)
            m.commit(.title)
            m.commit(.setting(.weightLimit))
            XCTAssertEqual(timeout.writes, 0)
            XCTAssertEqual(try f.auditCount(), 0)
        }
    }

    func testEditingBackToTheSavedValueAfterASaveWritesAgain() async throws {
        try await withSettingsFixture { f in
            let timeout = InMemoryTimerTimeout()
            let m = model(f, timeout: timeout)
            m.resultTimeout = "40"
            m.commit(.resultTimeout)
            m.resultTimeout = "30"
            m.commit(.resultTimeout)
            XCTAssertEqual(timeout.writes, 2)
            XCTAssertEqual(timeout.resultTimeoutSeconds, 30)
        }
    }

    func testAnOccupiedLevelIsDisabledWithAReason() async throws {
        try await withSettingsFixture { f in
            let level = try XCTUnwrap(f.engine.snapshot.levels.first)
            let id = try XCTUnwrap(level.id)
            XCTAssertNil(model(f).levelDisabledReason(id))
            _ = try f.addEntry(number: 1, level: id.rawValue)
            try f.engine.reload()
            XCTAssertEqual(
                model(f).levelDisabledReason(id),
                "\(level.name) has 1 car. Move or remove it before turning the level off.")
        }
    }

    func testAnOccupiedButDisabledLevelCanStillBeTurnedOn() async throws {
        try await withSettingsFixture { f in
            let id = try XCTUnwrap(f.engine.snapshot.levels.last?.id)
            let m = model(f)
            m.setLevel(id, enabled: false)
            XCTAssertNil(m.levelDisabledReason(id))
        }
    }

    func testOpenClassIsDisabledWithAReasonOnlyWhileOccupied() async throws {
        try await withSettingsFixture { f in
            XCTAssertNil(model(f).openClassDisabledReason)
            _ = try f.addEntry(number: 1, open: true)
            _ = try f.addEntry(number: 2, open: true)
            try f.engine.reload()
            XCTAssertEqual(
                model(f).openClassDisabledReason,
                "The Open class has 2 cars. Remove them before turning it off.")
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
            .staleProposal, .timerNotAttached, .timerSessionEnded, .timerCommandFailed("x"),
            .invalidTimerSettings, .heatNotFound(1), .heatNotArmable(.armed), .testRunBlocked(heat: 1),
            .noRunningHeat, .forceEndUnavailable, .heatRefused(.noPendingResult),
            .pendingResultExists(heat: 1), .invalidLaneResult(lane: 2, .invalidTime), .armingSuperseded(heat: 1),
            .correctionRefused(.notRerunnable(.queued)), .correctionRefused(.noResultToReview(.voided)),
            .correctionRefused(.emptyLineup), .correctionRefused(.swapNotAllowed(.armed)),
            .correctionRefused(.carNotInHeat(EntryID(1))), .correctionRefused(.noCarInLane(2)),
            .correctionRefused(.invalidLanes(1, 1)), .runNotFound(heat: 1, lane: 2),
            .laneOccupied(heat: 1, lane: 2),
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
    func testAShortTitleKeepsTheBaseSize() {
        let preview = BrandingPreview(title: "Worthy Derby", troopLine: nil, logoURL: nil)
        XCTAssertEqual(
            preview.titleFit(baseSize: 40, boxWidth: 10_000), TextFit(size: 40, truncates: false))
    }

    func testALongTitleShrinksByTheSharedHeaderRule() {
        let preview = BrandingPreview(
            title: String(repeating: "W", count: 40), troopLine: nil, logoURL: nil)
        let natural = CondensedFont.measuredWidth(of: preview.title, size: 40)
        let box = natural * 3 / 4
        XCTAssertEqual(
            preview.titleFit(baseSize: 40, boxWidth: box),
            PublicFit.headerTitle(baseSize: 40, naturalWidth: natural, boxWidth: box))
        XCTAssertLessThan(preview.titleFit(baseSize: 40, boxWidth: box).size, 40)
    }

    func testATitleTooWideEvenAtHalfSizeTruncates() {
        let preview = BrandingPreview(
            title: String(repeating: "W", count: 40), troopLine: nil, logoURL: nil)
        let fit = preview.titleFit(baseSize: 40, boxWidth: 20)
        XCTAssertEqual(fit, TextFit(size: 20, truncates: true))
    }

    func testTheLogoFitsTheHeaderBoxWithoutStretching() {
        let preview = BrandingPreview(title: "T", troopLine: nil, logoURL: nil)
        XCTAssertEqual(
            preview.logoSize(imageWidth: 1000, imageHeight: 1000), LogoSize(width: 72, height: 72))
        XCTAssertEqual(
            preview.logoSize(imageWidth: 1000, imageHeight: 100), LogoSize(width: 216, height: 21))
        XCTAssertNil(preview.logoSize(imageWidth: 0, imageHeight: 10))
    }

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
