import DerbyCore
import DerbyStore
import Foundation
import GRDB
import Testing

@testable import DerbyEngine

private let scoringEdits: [(SettingsField, @Sendable (inout Settings) -> Void)] = [
    (.dropSlowest, { $0.dropSlowest.toggle() }),
    (.weightLimit, { $0.weightLimit = Weight(hundredths: 450) }),
    (.awardsPerLevel, { $0.awardsPerLevel = 2 }),
    (.mergeBodyTypes, { $0.mergeBodyTypes.toggle() }),
    (.mergeLevels, { $0.mergeLevels.toggle() }),
    (.openClassEnabled, { $0.openClassEnabled.toggle() }),
]

private let nonScoringEdits: [(SettingsField, @Sendable (inout Settings) -> Void)] = [
    (.championEnabled, { $0.championEnabled.toggle() }),
    (.finalistsPerLevel, { $0.finalistsPerLevel = 2 }),
    (.showPhotos, { $0.showPhotos.toggle() }),
    (.standingsTopN, { $0.standingsTopN = 5 }),
    (.stageAndArm, { $0.stageAndArm.toggle() }),
    (.autoShowResult, { $0.autoShowResult.toggle() }),
    (.resultSeconds, { $0.resultSeconds = 30 }),
    (.standingsSeconds, { $0.standingsSeconds = 10 }),
    (.backupFolder, { $0.backupFolder = "/Volumes/Backup" }),
    (.cameraDevice, { $0.cameraDevice = "FaceTime HD" }),
]

@MainActor
private func proposal(
    _ h: EngineHarness, _ edit: @Sendable (inout Settings) -> Void
) throws -> ScoringProposal {
    guard case .needsConfirmation(let proposal) = try h.engine.updateSettings(edit) else {
        throw ExpectedProposal()
    }
    return proposal
}

private struct ExpectedProposal: Error {}

@MainActor
struct SettingsCommandTests {
    @Test func appliesTheEditAndPublishesTheNewSettings() async throws {
        try await withEngine { h in
            let result = try h.engine.updateSettings {
                $0.dropSlowest = false
                $0.awardsPerLevel = 2
            }
            #expect(result == .applied)
            #expect(h.engine.snapshot.settings.dropSlowest == false)
            #expect(h.engine.snapshot.settings.awardsPerLevel == 2)
            #expect(try h.settingsRecord().settings == h.engine.snapshot.settings)
        }
    }

    @Test func oneAuditRowPerChangedFieldSharingOneGroup() async throws {
        try await withEngine(now: at(900)) { h in
            try h.engine.updateSettings {
                $0.dropSlowest = false
                $0.weightLimit = Weight(hundredths: 450)
            }
            let rows = try h.auditRows()
            #expect(rows.count == 2)
            #expect(Set(rows.map(\.groupID)).count == 1)
            #expect(rows.allSatisfy { $0.command == "update-settings" && $0.entity == "settings" })
            #expect(rows.allSatisfy { $0.at == at(900) })
            let byField = Dictionary(uniqueKeysWithValues: rows.map { ($0.field!, $0) })
            #expect(byField["drop_slowest"]?.old == "1")
            #expect(byField["drop_slowest"]?.new == "0")
            #expect(byField["weight_limit"]?.old == "500")
            #expect(byField["weight_limit"]?.new == "450")
        }
    }

    @Test func anEditThatChangesNothingWritesNoAuditRow() async throws {
        try await withEngine { h in
            let result = try h.engine.updateSettings { $0.laneCount = 4 }
            let rows = try h.auditRows()
            #expect(result == .applied)
            #expect(rows.isEmpty)
        }
    }

    @Test(arguments: scoringEdits.map(\.0)) func scoringChangesApplyFreelyBeforeRacingStarts(
        field: SettingsField
    ) async throws {
        try await withEngine { h in
            let edit = scoringEdits.first { $0.0 == field }!.1
            let result = try h.engine.updateSettings(edit)
            let fields = try h.auditRows().map(\.field)
            #expect(result == .applied)
            #expect(fields == [field.rawValue])
        }
    }

    @Test(arguments: scoringEdits.map(\.0)) func scoringChangesNeedConfirmationOnceRacingStarted(
        field: SettingsField
    ) async throws {
        try await withEngine { h in
            try h.startRacing()
            let before = h.engine.snapshot.settings
            let auditBefore = try h.auditRows().count
            let edit = scoringEdits.first { $0.0 == field }!.1

            let result = try h.engine.updateSettings(edit)

            guard case .needsConfirmation(let proposal) = result else {
                Issue.record("expected a proposal")
                return
            }
            #expect(proposal.scoringFields == [field])
            #expect(proposal.before == before)
            #expect(h.engine.snapshot.settings == before)
            #expect(try h.settingsRecord().settings == before)
            #expect(try h.auditRows().count == auditBefore)
        }
    }

    @Test func confirmingAppliesExactlyTheProposedChange() async throws {
        try await withEngine { h in
            try h.startRacing()
            let pending = try proposal(h) {
                $0.dropSlowest = false
                $0.showPhotos = false
            }
            try h.engine.confirm(pending)
            #expect(h.engine.snapshot.settings == pending.after)
            #expect(h.engine.snapshot.settings.dropSlowest == false)
            let rows = try h.auditRows().filter { $0.command == "update-settings" }
            #expect(Set(rows.compactMap(\.field)) == ["drop_slowest", "show_photos"])
            #expect(Set(rows.map(\.groupID)).count == 1)
        }
    }

    @Test func theProposalListsBeforeAndAfterOfEveryChangedFieldAndFlagsScoringOnes() async throws {
        try await withEngine { h in
            try h.startRacing()
            let pending = try proposal(h) {
                $0.dropSlowest = false
                $0.awardsPerLevel = 2
                $0.showPhotos = false
            }
            #expect(
                pending.changes == [
                    SettingsChange(field: .dropSlowest, old: "1", new: "0"),
                    SettingsChange(field: .awardsPerLevel, old: "3", new: "2"),
                    SettingsChange(field: .showPhotos, old: "1", new: "0"),
                ])
            #expect(pending.scoringFields == [.dropSlowest, .awardsPerLevel])
        }
    }

    @Test func aProposalGoesStaleWhenTheStoredSettingsChangeAfterItWasMade() async throws {
        try await withEngine { h in
            try h.startRacing()
            let pending = try proposal(h) { $0.dropSlowest = false }
            try h.engine.updateSettings { $0.showPhotos = false }
            let afterOther = h.engine.snapshot.settings

            #expect(throws: EngineError.staleProposal) { try h.engine.confirm(pending) }

            #expect(h.engine.snapshot.settings == afterOther)
            #expect(h.engine.snapshot.settings.dropSlowest == true)
        }
    }

    @Test func aProposalCannotBeConfirmedTwice() async throws {
        try await withEngine { h in
            try h.startRacing()
            let pending = try proposal(h) { $0.dropSlowest = false }
            try h.engine.confirm(pending)
            #expect(throws: EngineError.staleProposal) { try h.engine.confirm(pending) }
        }
    }

    @Test func confirmingOneProposalNeverAppliesAnother() async throws {
        try await withEngine { h in
            try h.startRacing()
            let drop = try proposal(h) { $0.dropSlowest = false }
            let awards = try proposal(h) { $0.awardsPerLevel = 2 }
            try h.engine.confirm(drop)
            #expect(h.engine.snapshot.settings.awardsPerLevel == 3)
            #expect(throws: EngineError.staleProposal) { try h.engine.confirm(awards) }
            #expect(h.engine.snapshot.settings.awardsPerLevel == 3)
        }
    }

    @Test func confirmingRechecksTheOpenClassRuleAgainstTheCarsThatExistNow() async throws {
        try await withEngine { h in
            try h.startRacing()
            let pending = try proposal(h) { $0.openClassEnabled = false }
            try h.addEntry(number: 1, class: .open)
            #expect(throws: EngineError.openClassHasCars(count: 1)) {
                try h.engine.confirm(pending)
            }
            #expect(h.engine.snapshot.settings.openClassEnabled == true)
        }
    }

    @Test(arguments: nonScoringEdits.map(\.0)) func otherChangesNeverNeedConfirmation(
        field: SettingsField
    ) async throws {
        try await withEngine { h in
            try h.startRacing()
            let edit = nonScoringEdits.first { $0.0 == field }!.1
            #expect(try h.engine.updateSettings(edit) == .applied)
            #expect(try h.auditRows().last?.field == field.rawValue)
        }
    }

    @Test func aPendingResultDoesNotCountAsRacingStarted() async throws {
        try await withEngine { h in
            let entry = try h.addEntry(number: 1)
            try h.addRun(entryID: entry, accepted: false)
            #expect(h.engine.snapshot.racingStarted == false)
            #expect(try h.engine.updateSettings { $0.dropSlowest = false } == .applied)
        }
    }

    @Test func racingStartedFollowsTheFirstAcceptedRun() async throws {
        try await withEngine { h in
            #expect(h.engine.snapshot.racingStarted == false)
            try h.startRacing()
            try h.engine.reload()
            #expect(h.engine.snapshot.racingStarted == true)
        }
    }

    @Test(arguments: [
        (SettingsField.laneCount, { @Sendable (s: inout Settings) in s.laneCount = 3 }),
        (SettingsField.grouping, { @Sendable (s: inout Settings) in s.grouping = .separate }),
    ]) func laneCountAndGroupingLockOnceRacingStarted(
        field: SettingsField, edit: @Sendable (inout Settings) -> Void
    ) async throws {
        try await withEngine { h in
            let before = h.engine.snapshot.settings
            #expect(try h.engine.updateSettings(edit) == .applied)
            try h.engine.updateSettings { $0 = before }
            try h.startRacing()
            #expect(throws: EngineError.settingLockedAfterRacing(field)) {
                try h.engine.updateSettings(edit)
            }
            #expect(h.engine.snapshot.settings == before)
        }
    }

    @Test(arguments: [2, 3, 4]) func acceptsSupportedLaneCounts(lanes: Int) async throws {
        try await withEngine { h in
            try h.engine.updateSettings { $0.laneCount = lanes }
            #expect(h.engine.snapshot.settings.laneCount == lanes)
        }
    }

    @Test(arguments: [
        (SettingsField.laneCount, { @Sendable (s: inout Settings) in s.laneCount = 1 }),
        (SettingsField.laneCount, { @Sendable (s: inout Settings) in s.laneCount = 5 }),
        (SettingsField.awardsPerLevel, { @Sendable (s: inout Settings) in s.awardsPerLevel = 0 }),
        (SettingsField.awardsPerLevel, { @Sendable (s: inout Settings) in s.awardsPerLevel = 4 }),
        (SettingsField.finalistsPerLevel, { @Sendable (s: inout Settings) in s.finalistsPerLevel = 0 }),
        (SettingsField.finalistsPerLevel, { @Sendable (s: inout Settings) in s.finalistsPerLevel = 4 }),
        (SettingsField.standingsTopN, { @Sendable (s: inout Settings) in s.standingsTopN = 0 }),
        (SettingsField.resultSeconds, { @Sendable (s: inout Settings) in s.resultSeconds = 0 }),
        (SettingsField.standingsSeconds, { @Sendable (s: inout Settings) in s.standingsSeconds = 0 }),
        (SettingsField.resultSeconds, { @Sendable (s: inout Settings) in s.resultSeconds = 601 }),
        (SettingsField.standingsSeconds, { @Sendable (s: inout Settings) in s.standingsSeconds = 601 }),
        (SettingsField.weightLimit, { @Sendable (s: inout Settings) in s.weightLimit = Weight(hundredths: -1) }),
    ]) func rejectsOutOfRangeValuesAndChangesNothing(
        field: SettingsField, edit: @Sendable (inout Settings) -> Void
    ) async throws {
        try await withEngine { h in
            let before = h.engine.snapshot.settings
            #expect(throws: EngineError.invalidSetting(field)) { try h.engine.updateSettings(edit) }
            #expect(h.engine.snapshot.settings == before)
            let rows = try h.auditRows()
            #expect(rows.isEmpty)
        }
    }

    @Test(arguments: [0, 601, 100_000])
    func storedOutOfRangeDurationsDoNotBlockUnrelatedOrCorrectingEdits(stored: Int) async throws {
        try await withEngine { h in
            try h.store.database.write {
                try $0.execute(
                    sql: "UPDATE settings SET result_seconds = ?, standings_seconds = ?",
                    arguments: [stored, stored])
            }
            try h.engine.reload()
            try h.engine.updateSettings { $0.showPhotos = false }
            #expect(h.engine.snapshot.settings.showPhotos == false)
            #expect(h.engine.snapshot.settings.resultSeconds == stored)
            try h.engine.updateSettings { $0.resultSeconds = 20 }
            try h.engine.updateSettings { $0.standingsSeconds = 15 }
            #expect(try h.settingsRecord().settings.resultSeconds == 20)
            #expect(try h.settingsRecord().settings.standingsSeconds == 15)
        }
    }

    @Test func aChangedDurationIsStillValidatedWhenTheOtherIsStoredOutOfRange() async throws {
        try await withEngine { h in
            try h.store.database.write { try $0.execute(sql: "UPDATE settings SET standings_seconds = 0") }
            try h.engine.reload()
            #expect(throws: EngineError.invalidSetting(.resultSeconds)) {
                try h.engine.updateSettings { $0.resultSeconds = 601 }
            }
            #expect(h.engine.snapshot.settings.resultSeconds == 20)
        }
    }

    @Test func openClassCannotBeTurnedOffWhileItHasCars() async throws {
        try await withEngine { h in
            try h.addEntry(number: 1, class: .open)
            #expect(throws: EngineError.openClassHasCars(count: 1)) {
                try h.engine.updateSettings { $0.openClassEnabled = false }
            }
            #expect(h.engine.snapshot.settings.openClassEnabled == true)
            let rows = try h.auditRows()
            #expect(rows.filter { $0.command != "seed-entry" }.isEmpty)
        }
    }

    @Test func aBlockedOpenClassChangeAppliesNothingElseFromTheSameEdit() async throws {
        try await withEngine { h in
            try h.addEntry(number: 1, class: .open)
            #expect(throws: EngineError.openClassHasCars(count: 1)) {
                try h.engine.updateSettings {
                    $0.openClassEnabled = false
                    $0.showPhotos = false
                }
            }
            #expect(h.engine.snapshot.settings.showPhotos == true)
        }
    }

    @Test func openClassCanBeTurnedOffWithOnlyOfficialOrRemovedCars() async throws {
        try await withEngine { h in
            try h.addEntry(number: 1, level: 1)
            try h.addEntry(number: 2, class: .open, removed: true)
            try h.engine.updateSettings { $0.openClassEnabled = false }
            #expect(h.engine.snapshot.settings.openClassEnabled == false)
        }
    }

    @Test func withdrawnOpenCarsStillBlockTurningOffOpenClass() async throws {
        try await withEngine { h in
            try h.addEntry(number: 1, class: .open, withdrawn: true)
            #expect(throws: EngineError.openClassHasCars(count: 1)) {
                try h.engine.updateSettings { $0.openClassEnabled = false }
            }
        }
    }

    @Test func theOpenClassBlockComesBeforeTheScoringConfirmation() async throws {
        try await withEngine { h in
            try h.addEntry(number: 1, class: .open)
            try h.startRacing()
            #expect(throws: EngineError.openClassHasCars(count: 1)) {
                try h.engine.updateSettings { $0.openClassEnabled = false }
            }
        }
    }

    @Test func openClassCanBeTurnedOnAgainWithCars() async throws {
        try await withEngine { h in
            try h.engine.updateSettings { $0.openClassEnabled = false }
            try h.addEntry(number: 1, class: .open)
            try h.engine.updateSettings { $0.openClassEnabled = true }
            #expect(h.engine.snapshot.settings.openClassEnabled == true)
        }
    }

    @Test func settingsNotInTheEditAreKeptEvenWhenTheStoreDiffersFromTheSnapshot() async throws {
        try await withEngine { h in
            try h.store.perform("outside", at: at(1)) { tx in
                var record = SettingsRecord(settings: Settings())
                record.settings.cameraDevice = "USB Cam"
                try tx.update(
                    record, changes: [FieldChange(field: "camera_device", old: nil, new: "USB Cam")],
                    reason: nil)
            }
            try h.engine.updateSettings { $0.showPhotos = false }
            #expect(try h.settingsRecord().settings.cameraDevice == "USB Cam")
        }
    }
}

@MainActor
struct LevelCommandTests {
    @Test func aLevelWithCarsCannotBeTurnedOff() async throws {
        try await withEngine { h in
            try h.addEntry(number: 1, level: 2)
            try h.addEntry(number: 2, level: 2)
            #expect(throws: EngineError.levelHasCars(LevelID(2), count: 2)) {
                try h.engine.setLevelEnabled(LevelID(2), enabled: false)
            }
            #expect(h.engine.snapshot.levels.first { $0.id == LevelID(2) }?.enabled == true)
            let rows = try h.auditRows()
            #expect(rows.filter { $0.command != "seed-entry" }.isEmpty)
        }
    }

    @Test func carsInOtherLevelsAndRemovedCarsDoNotBlock() async throws {
        try await withEngine { h in
            try h.addEntry(number: 1, level: 1)
            try h.addEntry(number: 2, level: 2, removed: true)
            try h.engine.setLevelEnabled(LevelID(2), enabled: false)
            #expect(h.engine.snapshot.levels.first { $0.id == LevelID(2) }?.enabled == false)
        }
    }

    @Test func withdrawnCarsStillBlock() async throws {
        try await withEngine { h in
            try h.addEntry(number: 1, level: 3, withdrawn: true)
            #expect(throws: EngineError.levelHasCars(LevelID(3), count: 1)) {
                try h.engine.setLevelEnabled(LevelID(3), enabled: false)
            }
        }
    }

    @Test func anEmptyLevelCanBeTurnedOffAndOnAndEachChangeIsAudited() async throws {
        try await withEngine { h in
            try h.engine.setLevelEnabled(LevelID(4), enabled: false)
            try h.engine.setLevelEnabled(LevelID(4), enabled: true)
            let rows = try h.auditRows()
            #expect(rows.map(\.command) == ["set-level-enabled", "set-level-enabled"])
            #expect(rows.map(\.entity) == ["level", "level"])
            #expect(rows.map(\.entityID) == [4, 4])
            #expect(rows.map(\.field) == ["enabled", "enabled"])
            #expect(rows.map(\.new) == ["0", "1"])
            #expect(h.engine.snapshot.levels.first { $0.id == LevelID(4) }?.enabled == true)
        }
    }

    @Test func aLevelWithCarsCanBeTurnedOnAgain() async throws {
        try await withEngine { h in
            try h.engine.setLevelEnabled(LevelID(2), enabled: false)
            try h.addEntry(number: 1, level: 2)
            try h.engine.setLevelEnabled(LevelID(2), enabled: true)
            #expect(h.engine.snapshot.levels.first { $0.id == LevelID(2) }?.enabled == true)
        }
    }

    @Test func settingTheCurrentValueWritesNothing() async throws {
        try await withEngine { h in
            try h.engine.setLevelEnabled(LevelID(1), enabled: true)
            let rows = try h.auditRows()
            #expect(rows.isEmpty)
        }
    }

    @Test func anUnknownLevelIsRejected() async throws {
        try await withEngine { h in
            #expect(throws: EngineError.levelNotFound(LevelID(99))) {
                try h.engine.setLevelEnabled(LevelID(99), enabled: false)
            }
        }
    }
}
