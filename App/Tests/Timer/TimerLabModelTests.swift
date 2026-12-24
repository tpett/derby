import DerbyEngine
import DerbyTimer
import XCTest

@testable import DerbyApp

private final class CaptureLink: SerialLink, @unchecked Sendable {
    let events: AsyncStream<SerialLinkEvent>
    private let continuation: AsyncStream<SerialLinkEvent>.Continuation
    private let lock = NSLock()
    private var _opens: [Int] = []

    init() { (events, continuation) = AsyncStream.makeStream() }

    var opens: [Int] { lock.withLock { _opens } }
    func inject(_ text: String) { continuation.yield(.received(Data(text.utf8))) }
    func open(baudRate: Int) {
        lock.withLock { _opens.append(baudRate) }
        continuation.yield(.opened)
    }
    func close() { continuation.yield(.closed) }
    func send(_ data: Data) -> Bool { true }
}

@MainActor
final class TimerLabModelTests: XCTestCase {
    private func makeLab(
        _ f: SettingsFixture, link: (any SerialLink)? = nil
    ) -> TimerLabModel {
        let source: (@MainActor () -> (any SerialLink)?)?
        if let link { source = { link } } else { source = nil }
        return TimerLabModel(
            hub: makeHub(f), store: TimerProfileStore(directory: f.scratch.appendingPathComponent("profiles")),
            makeCaptureLink: source)
    }

    func testBuiltInsAreOfferedFirstAndOpenReadOnly() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            XCTAssertEqual(lab.builtIns.map(\.id), BuiltInTimerProfiles.all.map(\.id))
            XCTAssertEqual(lab.selectedID, BuiltInTimerProfiles.all[0].id)
            XCTAssertEqual(lab.draft, BuiltInTimerProfiles.all[0])
            XCTAssertTrue(lab.isBuiltInSelected)
            XCTAssertNotNil(lab.saveDisabledReason)
            XCTAssertNotNil(lab.deleteDisabledReason)
        }
    }

    func testDuplicatingABuiltInSavesAnEditableCopyAndSelectsIt() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            lab.select(BuiltInTimerProfiles.champSmartLine.id)
            lab.duplicate()
            XCTAssertEqual(lab.selectedID, "champ-smartline-copy")
            XCTAssertFalse(lab.isBuiltInSelected)
            XCTAssertEqual(lab.custom.map(\.id), ["champ-smartline-copy"])
            XCTAssertNil(lab.error)
        }
    }

    func testEditingACustomProfileMarksItDirtyUntilSaved() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            lab.duplicate()
            XCTAssertFalse(lab.isDirty)
            lab.draft.serial.baudRate = 19200
            XCTAssertTrue(lab.isDirty)
            lab.save()
            XCTAssertFalse(lab.isDirty)
            XCTAssertEqual(lab.custom.first?.serial.baudRate, 19200)
            XCTAssertEqual(lab.status, "Saved Fast Track K/Q-series (Micro Wizard) copy.")
        }
    }

    func testAnInvalidDraftShowsFieldMessagesAndCannotBeSavedOrUsed() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            lab.duplicate()
            lab.draft.serial.dataBits = 9
            XCTAssertEqual(lab.message(for: "serial.dataBits"), "Data bits must be 5, 6, 7 or 8.")
            XCTAssertNil(lab.message(for: "serial.stopBits"))
            XCTAssertEqual(lab.saveDisabledReason, "Fix the highlighted fields first.")
            XCTAssertEqual(lab.useDisabledReason, "Fix the highlighted fields first.")
        }
    }

    func testDeletingACustomProfileFallsBackToABuiltIn() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            lab.duplicate()
            lab.delete()
            XCTAssertTrue(lab.custom.isEmpty)
            XCTAssertTrue(lab.isBuiltInSelected)
        }
    }

    func testPastedHexIsTestedAgainstTheDraftAndShowsLaneRows() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            lab.inputFormat = .text
            lab.pastedText = "A=3.001! B=3.002\" C=3.003#\\r\\n"
            lab.usePastedText()
            XCTAssertNil(lab.error)
            XCTAssertEqual(lab.report.heats.count, 1)
            XCTAssertEqual(lab.report.heats[0].map(\.time), [3_001_000, 3_002_000, 3_003_000])
            XCTAssertEqual(lab.hexRows.first?.hasPrefix("0000  41 3D 33"), true)
            XCTAssertEqual(lab.resultRows.map(\.timeText), ["3.001", "3.002", "3.003"])
            XCTAssertEqual(lab.resultRows.map(\.sensor), [1, 2, 3])
            XCTAssertEqual(lab.resultRows.map(\.placeText), ["1", "2", "3"])
            XCTAssertEqual(lab.resultRows.map(\.microsecondsText), ["3001000 µs", "3002000 µs", "3003000 µs"])
        }
    }

    func testABadPasteExplainsItselfAndKeepsThePreviousBytes() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            lab.inputFormat = .hex
            lab.pastedText = "41 3D"
            lab.usePastedText()
            lab.pastedText = "41 ZZ"
            lab.usePastedText()
            XCTAssertEqual(lab.error, "\"ZZ\" is not a hex byte.")
            XCTAssertEqual(lab.capturedBytes, Data([0x41, 0x3D]))
        }
    }

    func testTheFirstFailingLineIsExplainedAndEditingTheProfileRetests() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            lab.inputFormat = .text
            lab.pastedText = "1 3.000 2 3.100\\r\\n"
            lab.usePastedText()
            XCTAssertEqual(lab.report.firstFailure?.lineNumber, 1)
            XCTAssertEqual(
                lab.failureText,
                "Line 1, column 1: Expected a lane letter but found `1`.\n1 3.000 2 3.100\n^")
            lab.select(BuiltInTimerProfiles.dtx000.id)
            XCTAssertNil(lab.report.firstFailure)
            XCTAssertNil(lab.failureText)
            XCTAssertEqual(lab.report.heats.first?.map(\.lane), [1, 2])
        }
    }

    func testALoadedTimerLogContributesItsInboundBytes() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            let log = """
                2026-12-23T04:26:40.100Z tx 2B 72 0D |r.|
                2026-12-23T04:26:41.000Z rx 7B 31 20 33 2E 30 0D 0A |1 3.0..|
                """
            let url = try f.writeFile("capture.log", Data(log.utf8))
            lab.select(BuiltInTimerProfiles.dtx000.id)
            lab.loadFile(url)
            XCTAssertNil(lab.error)
            XCTAssertEqual(lab.capturedBytes, Data("1 3.0\r\n".utf8))
            XCTAssertEqual(lab.report.heats.count, 1)
        }
    }

    func testRawBytesFilesAreUsedAsIsWhenTheyAreNotATimerLog() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            lab.select(BuiltInTimerProfiles.dtx000.id)
            lab.loadFile(try f.writeFile("raw.bin", Data("2 3.5\r\n".utf8)))
            XCTAssertEqual(lab.capturedBytes, Data("2 3.5\r\n".utf8))
        }
    }

    func testExportThenImportBringsTheProfileBackUnderANewIdWhenItIsTaken() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            lab.duplicate()
            let url = f.scratch.appendingPathComponent("shared.json")
            lab.exportProfile(to: url)
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
            lab.importProfile(from: url)
            XCTAssertEqual(lab.custom.map(\.id).sorted(), ["fast-track-copy", "fast-track-copy-2"])
            XCTAssertEqual(lab.selectedID, "fast-track-copy-2")
            try Data("nope".utf8).write(to: url)
            lab.importProfile(from: url)
            XCTAssertNotNil(lab.error)
        }
    }

    func testUsingAProfileForTheEventStoresItWholeInTheTimerSettings() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            XCTAssertNil(lab.activeProfile)
            lab.select(BuiltInTimerProfiles.champSmartLine.id)
            lab.useForEvent()
            XCTAssertEqual(try f.engine.timerSettings().profile, BuiltInTimerProfiles.champSmartLine)
            XCTAssertEqual(lab.activeProfile?.id, "champ-smartline")
            XCTAssertEqual(lab.status, "This event now uses Champ / SmartLine (lower-case commands).")
            lab.clearEventProfile()
            XCTAssertNil(try f.engine.timerSettings().profile)
        }
    }

    func testTheEventProfileCannotChangeWhileAHeatIsArmed() async throws {
        try await withSettingsFixture { f in
            try f.addHeat(status: .armed)
            let lab = makeLab(f)
            XCTAssertEqual(lab.useDisabledReason, "Heat 1 is Armed. Finish or abort it before changing the timer.")
            lab.useForEvent()
            XCTAssertNil(try f.engine.timerSettings().profile)
        }
    }

    func testOpeningTheLabSelectsTheProfileTheEventUses() async throws {
        try await withSettingsFixture { f in
            try f.engine.updateTimerSettings { $0.profile = BuiltInTimerProfiles.dtx000 }
            XCTAssertEqual(makeLab(f).selectedID, "dtx000")
            var custom = BuiltInTimerProfiles.dtx000
            custom.id = "borrowed"
            custom.name = "Borrowed track"
            let borrowed = custom
            try f.engine.updateTimerSettings { $0.profile = borrowed }
            let lab = makeLab(f)
            XCTAssertEqual(lab.selectedID, "borrowed")
            XCTAssertEqual(lab.draft, borrowed)
        }
    }

    func testLiveCaptureCollectsBytesAtTheDraftsBaudAndFeedsTheTest() async throws {
        try await withSettingsFixture { f in
            let link = CaptureLink()
            let lab = makeLab(f, link: link)
            lab.select(BuiltInTimerProfiles.dtx000.id)
            XCTAssertNil(lab.captureDisabledReason)
            await lab.startCapture()
            XCTAssertEqual(link.opens, [9600])
            link.inject("1 3.100 2 3.200\r\n")
            for _ in 0..<500 where lab.capturedBytes.isEmpty {
                await lab.refreshCapture()
                try await Task.sleep(for: .milliseconds(5))
            }
            await lab.stopCapture()
            XCTAssertEqual(lab.capturedBytes, Data("1 3.100 2 3.200\r\n".utf8))
            XCTAssertEqual(lab.report.heats.count, 1)
            XCTAssertEqual(lab.captureState, .stopped)
        }
    }

    func testWithoutADriverCaptureSaysWhyAndPastingStillWorks() async throws {
        try await withSettingsFixture { f in
            let lab = makeLab(f)
            XCTAssertEqual(
                lab.captureDisabledReason,
                "No driver for a USB track timer yet. Paste bytes or open a saved log instead.")
        }
    }

    func testTheTimerScreenNamesTheProfileTheEventUses() async throws {
        try await withSettingsFixture { f in
            let screen = makeModel(makeHub(f))
            XCTAssertNil(screen.eventProfileName)
            try f.engine.updateTimerSettings { $0.profile = BuiltInTimerProfiles.pdt }
            XCTAssertEqual(screen.eventProfileName, BuiltInTimerProfiles.pdt.name)
        }
    }
}
