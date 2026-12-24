import DerbyCore
import DerbyEngine
import DerbyStore
import XCTest

@testable import DerbyApp

@MainActor
final class RosterModelTests: XCTestCase {
    private func details(
        _ racer: String = "Pat", level: Int64? = 1, class racerClass: RacerClass = .official
    ) -> EntryDetails {
        EntryDetails(
            racerName: racer, carName: "Rocket", levelID: level.map(LevelID.init),
            class: racerClass, bodyType: .wood)
    }

    private func entry(_ f: SettingsFixture, number: Int) -> Entry {
        f.engine.snapshot.roster.first { $0.carNumber == number }!
    }

    private func fill(_ m: RosterModel, number: String = "", name: String = "Pat") {
        m.draft.carNumber = number
        m.draft.racerName = name
    }

    func testANewModelOffersABlankFormWithTheFirstEnabledLevel() async throws {
        try await withSettingsFixture { f in
            let m = RosterModel(engine: f.engine)
            XCTAssertNil(m.draft.entryID)
            XCTAssertEqual(m.draft.levelID, f.engine.snapshot.levels.first?.id)
        }
    }

    func testTilesAndRowsFollowTheEngineSnapshot() async throws {
        try await withSettingsFixture { f in
            let m = RosterModel(engine: f.engine)
            XCTAssertEqual(m.tiles.registered, 0)
            let id = try f.engine.addEntry(details(), carNumber: 5)
            XCTAssertEqual(m.tiles.registered, 1)
            XCTAssertEqual(m.tiles.stillToArrive, 1)
            XCTAssertEqual(m.rows.map(\.id), [id])
            try f.engine.withdraw(id)
            XCTAssertEqual(m.tiles.registered, 0)
            XCTAssertEqual(m.rows.map(\.chip), [.withdrawn])
        }
    }

    func testSelectingARowLoadsTheRacerIntoTheForm() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details("Asher"), carNumber: 14)
            let m = RosterModel(engine: f.engine)
            m.edit(id)
            XCTAssertEqual(m.draft.entryID, id)
            XCTAssertEqual(m.draft.racerName, "Asher")
            XCTAssertEqual(m.draft.carNumber, "14")
        }
    }

    func testEditingACarThatIsGoneReportsItAndKeepsTheForm() async throws {
        try await withSettingsFixture { f in
            let m = RosterModel(engine: f.engine)
            fill(m, name: "Draft")
            m.edit(EntryID(99))
            XCTAssertEqual(m.draft.racerName, "Draft")
            XCTAssertEqual(m.message?.isError, true)
        }
    }

    func testTypingACarNumberAndPressingReturnLoadsThatRacer() async throws {
        try await withSettingsFixture { f in
            _ = try f.engine.addEntry(details("Rowan"), carNumber: 21)
            let id = try f.engine.addEntry(details("Asher"), carNumber: 14)
            let m = RosterModel(engine: f.engine)
            m.draft.carNumber = "14"
            m.submitCarNumber()
            XCTAssertEqual(m.draft.entryID, id)
            XCTAssertEqual(m.draft.racerName, "Asher")
        }
    }

    func testReturnOnANumberNoCarHasKeepsTheTypedFormForANewRacer() async throws {
        try await withSettingsFixture { f in
            _ = try f.engine.addEntry(details(), carNumber: 21)
            let m = RosterModel(engine: f.engine)
            fill(m, number: "30", name: "New Kid")
            m.submitCarNumber()
            XCTAssertNil(m.draft.entryID)
            XCTAssertEqual(m.draft.racerName, "New Kid")
            XCTAssertEqual(m.draft.carNumber, "30")
        }
    }

    func testReturnOnABlankOrInvalidNumberLoadsNothing() async throws {
        try await withSettingsFixture { f in
            _ = try f.engine.addEntry(details(), carNumber: 1)
            let m = RosterModel(engine: f.engine)
            for text in ["", "abc", "0"] {
                m.draft.carNumber = text
                m.submitCarNumber()
                XCTAssertNil(m.draft.entryID, text)
            }
        }
    }

    func testReturnLoadsAWithdrawnCarButNotARemovedOne() async throws {
        try await withSettingsFixture { f in
            let withdrawn = try f.engine.addEntry(details(), carNumber: 1)
            let removed = try f.engine.addEntry(details(), carNumber: 2)
            try f.engine.withdraw(withdrawn)
            try f.engine.remove(removed, reason: nil)
            let m = RosterModel(engine: f.engine)
            m.draft.carNumber = "1"
            m.submitCarNumber()
            XCTAssertEqual(m.draft.entryID, withdrawn)
            m.newRacer()
            m.draft.carNumber = "2"
            m.submitCarNumber()
            XCTAssertNil(m.draft.entryID)
        }
    }

    func testSavingANewRacerAddsItChecksItInAndClearsTheForm() async throws {
        try await withSettingsFixture { f in
            let m = RosterModel(engine: f.engine)
            fill(m, number: "14", name: "Asher")
            let saved = await m.save()
            XCTAssertTrue(saved)
            let car = entry(f, number: 14)
            XCTAssertEqual(car.racerName, "Asher")
            XCTAssertTrue(car.checkedIn)
            XCTAssertNil(m.draft.entryID)
            XCTAssertEqual(m.draft.racerName, "")
            XCTAssertEqual(m.message?.isError, false)
        }
    }

    func testSavingWithABlankNumberRegistersAnUnnumberedCar() async throws {
        try await withSettingsFixture { f in
            let m = RosterModel(engine: f.engine)
            fill(m, name: "Pat")
            let saved = await m.save()
            XCTAssertTrue(saved)
            XCTAssertEqual(f.engine.snapshot.roster.map(\.carNumber), [nil])
            XCTAssertEqual(m.rows.map(\.numberText), ["—"])
        }
    }

    func testSavingRecordsTheWeightAndInspectionInCheckInOrder() async throws {
        try await withSettingsFixture { f in
            let m = RosterModel(engine: f.engine)
            fill(m, number: "3")
            m.draft.weight = "4.96"
            m.draft.inspection = .passed
            let saved = await m.save()
            XCTAssertTrue(saved)
            let car = entry(f, number: 3)
            XCTAssertEqual(car.weight, Weight(hundredths: 496))
            XCTAssertEqual(car.inspection, .passed)
            XCTAssertEqual(car.statusChip(weightLimit: f.engine.snapshot.settings.weightLimit), .ready)
        }
    }

    func testAnOverLimitWeightStillSaves() async throws {
        try await withSettingsFixture { f in
            let m = RosterModel(engine: f.engine)
            fill(m, number: "3")
            m.draft.weight = "5.04"
            XCTAssertEqual(m.draftChip, .overLimit)
            let saved = await m.save()
            XCTAssertTrue(saved)
            XCTAssertEqual(entry(f, number: 3).weight, Weight(hundredths: 504))
            XCTAssertEqual(m.rows.map(\.chip), [.overLimit])
        }
    }

    func testEditingACarSavesChangesAndKeepsItsNumberWhenTheFieldIsUnchanged() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details("Old"), carNumber: 8)
            let m = RosterModel(engine: f.engine)
            m.edit(id)
            m.draft.racerName = "New"
            let saved = await m.save()
            XCTAssertTrue(saved)
            let car = entry(f, number: 8)
            XCTAssertEqual(car.racerName, "New")
            XCTAssertEqual(car.id, id)
        }
    }

    func testSavingDoesNotRecheckInAWithdrawnCar() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details(), carNumber: 8)
            try f.engine.withdraw(id)
            let m = RosterModel(engine: f.engine)
            m.edit(id)
            m.draft.carName = "Renamed"
            let saved = await m.save()
            XCTAssertTrue(saved)
            let car = entry(f, number: 8)
            XCTAssertFalse(car.checkedIn)
            XCTAssertTrue(car.isWithdrawn)
        }
    }

    func testSavingTouchesNothingElseWhenNothingChanged() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details(), carNumber: 8)
            try f.engine.weigh(id, text: "4.90")
            try f.engine.inspect(id, .passed)
            let m = RosterModel(engine: f.engine)
            m.edit(id)
            let before = try f.auditCount()
            let saved = await m.save()
            XCTAssertTrue(saved)
            XCTAssertEqual(try f.auditCount(), before)
        }
    }

    func testADuplicateNumberIsRefusedWithNothingWrittenAndTheFormKept() async throws {
        try await withSettingsFixture { f in
            _ = try f.engine.addEntry(details(), carNumber: 8)
            let m = RosterModel(engine: f.engine)
            fill(m, number: "8", name: "Second")
            let before = try f.auditCount()
            let saved = await m.save()
            XCTAssertFalse(saved)
            XCTAssertEqual(f.engine.snapshot.roster.count, 1)
            XCTAssertEqual(try f.auditCount(), before)
            XCTAssertEqual(m.draft.racerName, "Second")
            XCTAssertEqual(m.message?.isError, true)
        }
    }

    func testAnInvalidWeightIsRefusedBeforeAnythingIsWritten() async throws {
        try await withSettingsFixture { f in
            let m = RosterModel(engine: f.engine)
            fill(m, number: "8")
            m.draft.weight = "heavy"
            let before = try f.auditCount()
            let saved = await m.save()
            XCTAssertFalse(saved)
            XCTAssertTrue(f.engine.snapshot.roster.isEmpty)
            XCTAssertEqual(try f.auditCount(), before)
        }
    }

    func testSaveIsBlockedWithAReasonWhileTheFormHasAProblem() async throws {
        try await withSettingsFixture { f in
            let m = RosterModel(engine: f.engine)
            XCTAssertEqual(m.saveBlocker, "Enter the racer's name.")
            m.draft.racerName = "Pat"
            XCTAssertNil(m.saveBlocker)
        }
    }

    func testANewRacerSavedBeforeALaterStepFailsIsNotAddedTwiceOnRetry() async throws {
        try await withSettingsFixture { f in
            let m = RosterModel(engine: f.engine)
            fill(m, number: "6")
            m.draft.pendingPhoto = f.scratch.appendingPathComponent("missing.png")
            let first = await m.save()
            XCTAssertFalse(first)
            XCTAssertEqual(f.engine.snapshot.roster.count, 1)
            XCTAssertEqual(m.draft.entryID, f.engine.snapshot.roster[0].id)
            XCTAssertNil(m.draft.pendingPhoto)
            XCTAssertEqual(m.message?.isError, true)
            let second = await m.save()
            XCTAssertTrue(second)
            XCTAssertEqual(f.engine.snapshot.roster.count, 1)
        }
    }

    func testFailedInspectionOffersMoveToOpenOnlyForOfficialCars() async throws {
        try await withSettingsFixture { f in
            let m = RosterModel(engine: f.engine)
            XCTAssertNil(m.moveToOpenOffer)
            m.draft.inspection = .failed
            XCTAssertEqual(m.moveToOpenOffer, .available)
            m.draft.inspection = .passed
            XCTAssertNil(m.moveToOpenOffer)
            m.draft.inspection = .failed
            m.draft.racerClass = .open
            XCTAssertNil(m.moveToOpenOffer)
        }
    }

    func testMoveToOpenIsOfferedButDisabledWithAReasonWhenOpenClassIsOff() async throws {
        try await withSettingsFixture { f in
            try f.engine.updateSettings { $0.openClassEnabled = false }
            let m = RosterModel(engine: f.engine)
            m.draft.inspection = .failed
            guard case .unavailable(let reason) = m.moveToOpenOffer else {
                return XCTFail("expected an unavailable offer")
            }
            XCTAssertFalse(reason.isEmpty)
        }
    }

    func testMovingAFailedCarToOpenSavesItThenChangesItsClassKeepingItsLevel() async throws {
        try await withSettingsFixture { f in
            let m = RosterModel(engine: f.engine)
            fill(m, number: "9")
            m.draft.weight = "4.90"
            m.draft.inspection = .failed
            await m.moveToOpen()
            let car = entry(f, number: 9)
            XCTAssertEqual(car.class, .open)
            XCTAssertEqual(car.levelID, LevelID(1))
            XCTAssertEqual(car.inspection, .failed)
            XCTAssertEqual(m.draft.entryID, car.id)
            XCTAssertEqual(m.draft.racerClass, .open)
        }
    }

    func testMovingToOpenWithABadFormChangesNothing() async throws {
        try await withSettingsFixture { f in
            let m = RosterModel(engine: f.engine)
            m.draft.inspection = .failed
            await m.moveToOpen()
            XCTAssertTrue(f.engine.snapshot.roster.isEmpty)
            XCTAssertEqual(m.message?.isError, true)
        }
    }

    func testWithdrawAndReinstateActOnTheLoadedCar() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details(), carNumber: 2)
            let m = RosterModel(engine: f.engine)
            XCTAssertFalse(m.canWithdraw)
            m.edit(id)
            XCTAssertTrue(m.canWithdraw)
            m.withdraw()
            XCTAssertTrue(entry(f, number: 2).isWithdrawn)
            XCTAssertTrue(m.isLoadedCarWithdrawn)
            m.reinstate()
            XCTAssertFalse(entry(f, number: 2).isWithdrawn)
            XCTAssertFalse(m.isLoadedCarWithdrawn)
        }
    }

    func testRemovingTheLoadedCarRecordsTheReasonAndClearsTheForm() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details(), carNumber: 2)
            let m = RosterModel(engine: f.engine)
            m.edit(id)
            m.remove(reason: "Duplicate registration")
            let car = try XCTUnwrap(f.engine.snapshot.roster.first)
            XCTAssertTrue(car.isRemoved)
            XCTAssertEqual(car.removedReason, "Duplicate registration")
            XCTAssertNil(m.draft.entryID)
            XCTAssertTrue(m.rows.isEmpty)
        }
    }

    func testCheckInFromARowMarksTheCarPresent() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details(), carNumber: 2)
            let m = RosterModel(engine: f.engine)
            m.perform(.checkIn, on: id)
            XCTAssertTrue(entry(f, number: 2).checkedIn)
        }
    }

    func testTheWeighRowActionLoadsTheCarAndAsksForTheWeightField() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details(), carNumber: 2)
            let m = RosterModel(engine: f.engine)
            m.perform(.weigh, on: id)
            XCTAssertEqual(m.draft.entryID, id)
            XCTAssertEqual(m.focusRequest, .weight)
        }
    }

    func testAssignNumbersFillsGapsAndReportsHowManyCarsWereNumbered() async throws {
        try await withSettingsFixture { f in
            _ = try f.engine.addEntry(details(), carNumber: 1)
            _ = try f.engine.addEntry(details(), carNumber: nil)
            _ = try f.engine.addEntry(details(), carNumber: nil)
            let m = RosterModel(engine: f.engine)
            XCTAssertNil(m.assignNumbersBlocker)
            m.assignNumbers()
            XCTAssertEqual(f.engine.snapshot.roster.map(\.carNumber), [1, 2, 3])
            XCTAssertEqual(m.message?.text, "Numbered 2 cars.")
            XCTAssertNotNil(m.assignNumbersBlocker)
        }
    }

    func testAssignNumbersIgnoresRemovedUnnumberedCars() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details(), carNumber: nil)
            try f.engine.remove(id, reason: nil)
            let m = RosterModel(engine: f.engine)
            XCTAssertNotNil(m.assignNumbersBlocker)
        }
    }

    func testChoosingAPhotoForAnExistingCarAttachesItAtOnce() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details(), carNumber: 2)
            let source = try f.writeFile("car.png", try f.pngData(width: 40, height: 30))
            let m = RosterModel(engine: f.engine)
            m.edit(id)
            await m.attachPhoto(from: source)
            XCTAssertNotNil(f.engine.snapshot.photoURLs[id])
            XCTAssertEqual(m.photoURL, f.engine.snapshot.photoURLs[id])
        }
    }

    func testAPhotoChosenForANewRacerWaitsForSaveAndPreviewsTheSourceMeanwhile() async throws {
        try await withSettingsFixture { f in
            let source = try f.writeFile("car.png", try f.pngData(width: 40, height: 30))
            let m = RosterModel(engine: f.engine)
            fill(m, number: "2")
            await m.attachPhoto(from: source)
            XCTAssertEqual(m.photoURL, source)
            XCTAssertTrue(f.engine.snapshot.photoURLs.isEmpty)
            let saved = await m.save()
            XCTAssertTrue(saved)
            let id = try XCTUnwrap(f.engine.snapshot.roster.first?.id)
            XCTAssertNotNil(f.engine.snapshot.photoURLs[id])
        }
    }

    func testACapturedPhotoForAnUnsavedRacerSurvivesTheCameraSheetDeletingItsFile() async throws {
        try await withSettingsFixture { f in
            let capture = try f.writeFile("capture.png", try f.pngData(width: 40, height: 30))
            let m = RosterModel(engine: f.engine)
            fill(m, number: "2")
            let taken = await m.attachCapture(from: capture)
            XCTAssertTrue(taken)
            try FileManager.default.removeItem(at: capture)
            let preview = try XCTUnwrap(m.photoURL)
            XCTAssertTrue(FileManager.default.fileExists(atPath: preview.path))

            let saved = await m.save()
            XCTAssertTrue(saved)
            let id = try XCTUnwrap(f.engine.snapshot.roster.first?.id)
            XCTAssertNotNil(f.engine.snapshot.photoURLs[id])
            XCTAssertFalse(FileManager.default.fileExists(atPath: preview.path))
        }
    }

    func testAnUnsavedCapturedPhotoIsRemovedWhenTheFormMovesToAnotherRacer() async throws {
        try await withSettingsFixture { f in
            let other = try f.engine.addEntry(details("Other"), carNumber: 9)
            let capture = try f.writeFile("capture.png", try f.pngData(width: 40, height: 30))
            let m = RosterModel(engine: f.engine)
            fill(m, number: "2")
            await m.attachCapture(from: capture)
            let preview = try XCTUnwrap(m.photoURL)
            m.edit(other)
            m.discardAndContinue()
            XCTAssertFalse(FileManager.default.fileExists(atPath: preview.path))
        }
    }

    func testAnUnsavedCapturedPhotoIsRemovedWhenTheModelGoesAway() async throws {
        try await withSettingsFixture { f in
            let capture = try f.writeFile("capture.png", try f.pngData(width: 40, height: 30))
            var model: RosterModel? = RosterModel(engine: f.engine)
            fill(try XCTUnwrap(model), number: "2")
            await model?.attachCapture(from: capture)
            let preview = try XCTUnwrap(model?.photoURL)
            XCTAssertTrue(FileManager.default.fileExists(atPath: preview.path))
            model = nil
            XCTAssertFalse(FileManager.default.fileExists(atPath: preview.path))
        }
    }

    func testDiscardingTheCapturedPhotoRemovesItAndClearsThePreview() async throws {
        try await withSettingsFixture { f in
            let capture = try f.writeFile("capture.png", try f.pngData(width: 40, height: 30))
            let m = RosterModel(engine: f.engine)
            fill(m, number: "2")
            await m.attachCapture(from: capture)
            let preview = try XCTUnwrap(m.photoURL)
            m.discardCapturedPhoto()
            XCTAssertFalse(FileManager.default.fileExists(atPath: preview.path))
            XCTAssertNil(m.photoURL)
        }
    }

    func testACapturedPhotoForASavedRacerIsStoredAtOnce() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details(), carNumber: 2)
            let capture = try f.writeFile("capture.png", try f.pngData(width: 40, height: 30))
            let m = RosterModel(engine: f.engine)
            m.edit(id)
            let taken = await m.attachCapture(from: capture)
            XCTAssertTrue(taken)
            XCTAssertNotNil(f.engine.snapshot.photoURLs[id])
        }
    }

    func testAPhotoThatCannotBeReadIsReportedAndLeavesTheCarAlone() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details(), carNumber: 2)
            let source = try f.writeFile("notes.png", Data("nope".utf8))
            let m = RosterModel(engine: f.engine)
            m.edit(id)
            await m.attachPhoto(from: source)
            XCTAssertNil(f.engine.snapshot.photoURLs[id])
            XCTAssertEqual(m.message?.isError, true)
        }
    }

    func testAPhotoInFlightBlocksSwitchingRacersAndSavingUntilItFinishes() async throws {
        try await withSettingsFixture { f in
            let first = try f.engine.addEntry(details("First"), carNumber: 1)
            let second = try f.engine.addEntry(details("Second"), carNumber: 2)
            let source = try f.writeFile("car.png", try f.pngData(width: 40, height: 30))
            let started = RosterGate()
            let release = RosterGate()
            let m = RosterModel(
                engine: f.engine,
                setPhoto: { id, url in
                    await started.open()
                    await release.wait()
                    try await f.engine.setPhoto(id, from: url)
                })
            m.edit(first)
            XCTAssertNil(m.busyReason)
            let task = Task { _ = await m.attachPhoto(from: source) }
            await started.wait()
            XCTAssertNotNil(m.busyReason)

            m.edit(second)
            XCTAssertEqual(m.draft.entryID, first)
            m.newRacer()
            XCTAssertEqual(m.draft.entryID, first)
            let saved = await m.save()
            XCTAssertFalse(saved)
            m.withdraw()
            XCTAssertFalse(f.engine.snapshot.roster.contains { $0.isWithdrawn })

            await release.open()
            await task.value
            XCTAssertNil(m.busyReason)
            XCTAssertNotNil(f.engine.snapshot.photoURLs[first])
            XCTAssertNil(f.engine.snapshot.photoURLs[second])
            XCTAssertEqual(m.message, RosterModel.Message(text: "Photo saved.", isError: false))
            m.edit(second)
            XCTAssertEqual(m.draft.entryID, second)
        }
    }

    func testAFailedPhotoReportsItsErrorAndReleasesTheForm() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details(), carNumber: 1)
            let m = RosterModel(engine: f.engine, setPhoto: { _, _ in throw EngineError.photoUnreadable })
            m.edit(id)
            await m.attachPhoto(from: f.scratch)
            XCTAssertNil(m.busyReason)
            XCTAssertEqual(m.message?.isError, true)
        }
    }

    func testEachSaveIsOneAuditGroup() async throws {
        try await withSettingsFixture { f in
            let m = RosterModel(engine: f.engine)
            fill(m, number: "3")
            m.draft.weight = "4.90"
            m.draft.inspection = .passed
            let saved = await m.save()
            XCTAssertTrue(saved)
            let groups = Set(try f.store.auditEntries().map(\.groupID))
            XCTAssertEqual(groups.count, 1)
        }
    }

    func testClearingTheWeightOfASavedCarPersistsTheClear() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details(), carNumber: 3)
            try f.engine.weigh(id, text: "4.90")
            let m = RosterModel(engine: f.engine)
            m.edit(id)
            m.draft.weight = ""
            let saved = await m.save()
            XCTAssertTrue(saved)
            XCTAssertNil(entry(f, number: 3).weight)
        }
    }

    func testClearingAnExistingCarNumberIsRefusedWithAReasonAndNothingChanges() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details("Old"), carNumber: 3)
            let m = RosterModel(engine: f.engine)
            m.edit(id)
            m.draft.carNumber = ""
            m.draft.racerName = "New"
            let before = try f.auditCount()
            let saved = await m.save()
            XCTAssertFalse(saved)
            XCTAssertEqual(m.message?.isError, true)
            XCTAssertEqual(entry(f, number: 3).racerName, "Old")
            XCTAssertEqual(try f.auditCount(), before)
        }
    }

    func testSavingAChangedWeightOrInspectionDoesNotCheckInAWithdrawnAbsentCar() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details(), carNumber: 3)
            try f.engine.withdraw(id)
            let m = RosterModel(engine: f.engine)
            m.edit(id)
            m.draft.weight = "4.90"
            m.draft.inspection = .passed
            let saved = await m.save()
            XCTAssertTrue(saved)
            let car = entry(f, number: 3)
            XCTAssertEqual(car.weight, Weight(hundredths: 490))
            XCTAssertEqual(car.inspection, .passed)
            XCTAssertFalse(car.checkedIn)
        }
    }

    func testMovingToOpenIsOneAuditGroupWithTheSave() async throws {
        try await withSettingsFixture { f in
            let m = RosterModel(engine: f.engine)
            fill(m, number: "9")
            m.draft.inspection = .failed
            await m.moveToOpen()
            XCTAssertEqual(Set(try f.store.auditEntries().map(\.groupID)).count, 1)
        }
    }

    func testTheLevelChoicesKeepADisabledLevelTheLoadedCarStillUses() async throws {
        try await withSettingsFixture { f in
            try f.engine.setLevelEnabled(LevelID(2), enabled: false)
            _ = try f.addEntry(number: 2, level: 2)
            try f.engine.reload()
            let m = RosterModel(engine: f.engine)
            XCTAssertFalse(m.levelChoices.contains { $0.id == LevelID(2) })
            m.edit(f.engine.snapshot.roster[0].id)
            XCTAssertTrue(m.levelChoices.contains { $0.id == LevelID(2) })
        }
    }

    func testOpenIsNotAClassChoiceWhenTheClassIsOffUnlessTheCarIsAlreadyOpen() async throws {
        try await withSettingsFixture { f in
            try f.engine.updateSettings { $0.openClassEnabled = false }
            _ = try f.addEntry(number: 2, open: true)
            try f.engine.reload()
            let m = RosterModel(engine: f.engine)
            XCTAssertEqual(m.classChoices, [.official])
            m.edit(f.engine.snapshot.roster[0].id)
            XCTAssertEqual(m.classChoices, [.official, .open])
        }
    }

    func testSavingAnOpenCarWithoutALevelWorks() async throws {
        try await withSettingsFixture { f in
            let m = RosterModel(engine: f.engine)
            fill(m, number: "4")
            m.draft.racerClass = .open
            m.draft.levelID = nil
            let saved = await m.save()
            XCTAssertTrue(saved)
            XCTAssertNil(entry(f, number: 4).levelID)
        }
    }

    func testFiltersApplyToTheRowsButNotToTheTiles() async throws {
        try await withSettingsFixture { f in
            _ = try f.engine.addEntry(details("Ann", level: 1), carNumber: 1)
            _ = try f.engine.addEntry(details("Bob", level: 2), carNumber: 2)
            let m = RosterModel(engine: f.engine)
            m.filter.level = .level(LevelID(2))
            XCTAssertEqual(m.rows.map(\.numberText), ["2"])
            XCTAssertEqual(m.tiles.registered, 2)
        }
    }

    func testAnOverrideIsOfferedOnlyOnceACarIsLoaded() async throws {
        try await withSettingsFixture { f in
            let m = RosterModel(engine: f.engine)
            XCTAssertEqual(m.overrideOffer, .unavailable("Load a racer first."))
        }
    }

    func testMarkingACarReadyDespiteAFailedCheckRecordsTheReasonAndOffersToClearIt() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details(), carNumber: 7)
            let m = RosterModel(engine: f.engine)
            m.edit(id)
            XCTAssertEqual(m.overrideOffer, .mark)
            m.setOverrideReady(true, reason: "  Judge OK'd the weight  ")
            let car = entry(f, number: 7)
            XCTAssertTrue(car.overrideReady)
            XCTAssertEqual(car.schedulingEligibility(weightLimit: m.weightLimit), .overridden)
            XCTAssertEqual(m.overrideOffer, .clear)
            XCTAssertEqual(m.message, RosterModel.Message(text: "Marked ready by override.", isError: false))
        }
    }

    func testAnOverrideWithoutAReasonIsRefusedAndChangesNothing() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details(), carNumber: 7)
            let m = RosterModel(engine: f.engine)
            m.edit(id)
            m.setOverrideReady(true, reason: "   ")
            XCTAssertFalse(entry(f, number: 7).overrideReady)
            XCTAssertEqual(
                m.message,
                RosterModel.Message(text: "Enter a reason for the override.", isError: true))
        }
    }

    func testClearingAnOverrideNeedsAReasonAndRestoresTheCheckInRule() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details(), carNumber: 7)
            try f.engine.setOverrideReady(id, true, reason: "Judge")
            let m = RosterModel(engine: f.engine)
            m.edit(id)
            m.setOverrideReady(false, reason: "")
            XCTAssertTrue(entry(f, number: 7).overrideReady)
            m.setOverrideReady(false, reason: "Reweighed")
            let car = entry(f, number: 7)
            XCTAssertFalse(car.overrideReady)
            XCTAssertEqual(car.schedulingEligibility(weightLimit: m.weightLimit), .ineligible)
            XCTAssertEqual(m.overrideOffer, .mark)
            XCTAssertEqual(m.message, RosterModel.Message(text: "Override cleared.", isError: false))
        }
    }

    func testACarThatAlreadyMeetsTheCheckInRuleHasNothingToOverride() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.saveCheckIn(
                nil,
                CheckInSave(
                    details: details(), carNumber: 7, weight: Weight(hundredths: 400),
                    inspection: .passed))
            let m = RosterModel(engine: f.engine)
            m.edit(id)
            XCTAssertEqual(
                m.overrideOffer, .unavailable("This car already meets the check-in rules."))
        }
    }

    func testAWithdrawnCarCannotBeOverridden() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details(), carNumber: 7)
            try f.engine.withdraw(id)
            let m = RosterModel(engine: f.engine)
            m.edit(id)
            XCTAssertEqual(m.overrideOffer, .unavailable("Reinstate this car first."))
        }
    }

    func testUnsavedEditsBlockTheOverrideUntilTheyAreSaved() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details(), carNumber: 7)
            let m = RosterModel(engine: f.engine)
            m.edit(id)
            XCTAssertEqual(m.overrideOffer, .mark)
            m.draft.weight = "4.50"
            XCTAssertEqual(m.overrideOffer, .unavailable("Save changes before overriding."))
            m.setOverrideReady(true, reason: "Judge")
            XCTAssertFalse(entry(f, number: 7).overrideReady)
            XCTAssertEqual(m.message?.isError, true)
            m.edit(id)
            m.discardAndContinue()
            XCTAssertEqual(m.overrideOffer, .mark)
        }
    }

    func testUnsavedEditsAlsoBlockClearingAnOverride() async throws {
        try await withSettingsFixture { f in
            let id = try f.engine.addEntry(details(), carNumber: 7)
            try f.engine.setOverrideReady(id, true, reason: "Judge")
            let m = RosterModel(engine: f.engine)
            m.edit(id)
            XCTAssertEqual(m.overrideOffer, .clear)
            m.draft.carName = "Changed"
            XCTAssertEqual(m.overrideOffer, .unavailable("Save changes before overriding."))
        }
    }
}
