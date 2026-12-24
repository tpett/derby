import XCTest

@testable import DerbyApp

@MainActor
final class CameraSheetModelTests: XCTestCase {
    private struct Attached {
        var url: URL
        var data: Data?
    }

    private final class Recorder {
        var attached: [Attached] = []
        var failure: String?
    }

    private func make(
        _ provider: FakeCaptureProvider, recorder: Recorder = Recorder()
    ) -> CameraSheetModel {
        CameraSheetModel(provider: provider) { url in
            recorder.attached.append(Attached(url: url, data: try? Data(contentsOf: url)))
            return recorder.failure
        }
    }

    func testOpeningWithAccessStartsTheFirstCamera() async {
        let provider = FakeCaptureProvider(cameras: [FakeCaptureProvider.usb, FakeCaptureProvider.builtIn])
        let model = make(provider)
        await model.open()
        XCTAssertEqual(model.phase, .live)
        XCTAssertEqual(model.selectedID, "built-in")
        XCTAssertEqual(provider.started, ["built-in"])
        XCTAssertEqual(provider.accessRequests, 0)
        XCTAssertNil(model.captureBlocker)
    }

    func testFirstOpenAsksForAccessOnceAndStartsWhenGranted() async {
        let provider = FakeCaptureProvider(authorization: .notDetermined)
        let model = make(provider)
        await model.open()
        XCTAssertEqual(provider.accessRequests, 1)
        XCTAssertEqual(model.phase, .live)
    }

    func testRefusedAccessShowsGuidanceAndNeverStartsACamera() async {
        let provider = FakeCaptureProvider(authorization: .notDetermined, accessGrantedOnRequest: false)
        let model = make(provider)
        await model.open()
        XCTAssertEqual(model.phase, .denied)
        XCTAssertTrue(provider.started.isEmpty)
        XCTAssertNotNil(model.captureBlocker)
        await model.retry()
        XCTAssertEqual(provider.accessRequests, 1)
    }

    func testDeniedAndRestrictedDoNotPromptAgain() async {
        let denied = FakeCaptureProvider(authorization: .denied)
        let deniedModel = make(denied)
        await deniedModel.open()
        XCTAssertEqual(deniedModel.phase, .denied)
        XCTAssertEqual(denied.accessRequests, 0)

        let restricted = FakeCaptureProvider(authorization: .restricted)
        let restrictedModel = make(restricted)
        await restrictedModel.open()
        XCTAssertEqual(restrictedModel.phase, .restricted)
        XCTAssertEqual(restricted.accessRequests, 0)
    }

    func testNoCameraIsAStateAndPlugginginOneStartsIt() async {
        let provider = FakeCaptureProvider(cameras: [])
        let model = make(provider)
        await model.open()
        XCTAssertEqual(model.phase, .noCamera)
        XCTAssertNotNil(model.captureBlocker)

        provider.plugIn(FakeCaptureProvider.usb)
        await model.pendingRefresh?.value
        XCTAssertEqual(model.phase, .live)
        XCTAssertEqual(model.selectedID, "usb-1")
    }

    func testUnpluggingTheSelectedCameraFallsBackThenToNoCamera() async {
        let provider = FakeCaptureProvider(cameras: [FakeCaptureProvider.builtIn, FakeCaptureProvider.usb])
        let model = make(provider)
        await model.open()
        await model.select("usb-1")
        provider.unplug("usb-1")
        await model.pendingRefresh?.value
        XCTAssertEqual(model.selectedID, "built-in")
        XCTAssertEqual(model.phase, .live)
        XCTAssertEqual(provider.started.last, "built-in")

        provider.unplug("built-in")
        await model.pendingRefresh?.value
        XCTAssertEqual(model.phase, .noCamera)
        XCTAssertNil(model.selectedID)
        XCTAssertGreaterThan(provider.stopCount, 0)
    }

    func testAnUnrelatedCameraChangeKeepsTheRunningCameraWithoutRestarting() async {
        let provider = FakeCaptureProvider()
        let model = make(provider)
        await model.open()
        provider.plugIn(FakeCaptureProvider.phone)
        await model.pendingRefresh?.value
        XCTAssertEqual(provider.started, ["built-in"])
        XCTAssertEqual(model.cameras.map(\.id), ["built-in", "phone"])
    }

    func testPickingACameraRestartsOnIt() async {
        let provider = FakeCaptureProvider(cameras: [FakeCaptureProvider.builtIn, FakeCaptureProvider.phone])
        let model = make(provider)
        await model.open()
        await model.select("phone")
        XCTAssertEqual(model.selectedID, "phone")
        XCTAssertEqual(provider.started, ["built-in", "phone"])
        XCTAssertEqual(model.phase, .live)
    }

    func testALateFinishingStartForASupersededCameraDoesNotOverrideTheNewerOne() async {
        let provider = FakeCaptureProvider(cameras: [FakeCaptureProvider.builtIn, FakeCaptureProvider.usb])
        provider.startFailures["built-in"] = "slow camera failed"
        let gate = CameraGate()
        addTeardownBlock { @MainActor in gate.open() }
        provider.beforeStart = { id in if id == "built-in" { await gate.wait() } }
        let model = make(provider)
        let opening = Task { await model.open() }
        await gate.waitUntilWaiting("the slow camera start")
        provider.beforeStart = { _ in }
        await model.select("usb-1")
        gate.open()
        await opening.value
        XCTAssertEqual(model.phase, .live)
        XCTAssertEqual(model.selectedID, "usb-1")
    }

    func testACameraThatFailsToStartReportsItAndRetryTriesAgain() async {
        let provider = FakeCaptureProvider()
        provider.startFailures["built-in"] = "Camera is in use"
        let model = make(provider)
        await model.open()
        XCTAssertEqual(model.phase, .stopped("Camera is in use"))
        XCTAssertNotNil(model.captureBlocker)

        provider.startFailures = [:]
        await model.retry()
        XCTAssertEqual(model.phase, .live)
        XCTAssertEqual(provider.started, ["built-in", "built-in"])
    }

    func testASessionThatEndsWhileLiveStopsCaptureUntilRetried() async {
        let provider = FakeCaptureProvider()
        let model = make(provider)
        await model.open()
        provider.onSessionEnded?("The camera was disconnected.")
        XCTAssertEqual(model.phase, .stopped("The camera was disconnected."))
        await model.capture()
        XCTAssertEqual(provider.captureCount, 0)
        await model.retry()
        XCTAssertEqual(model.phase, .live)
    }

    func testRevokedAccessWhileOpenIsNoticedAndRegrantResumes() async {
        let provider = FakeCaptureProvider()
        let model = make(provider)
        await model.open()
        provider.authorization = .denied
        await model.refreshAuthorization()
        XCTAssertEqual(model.phase, .denied)
        XCTAssertEqual(provider.stopCount, 1)

        provider.authorization = .authorized
        await model.refreshAuthorization()
        XCTAssertEqual(model.phase, .live)
    }

    func testRefreshingWhileLiveDoesNotRestartTheCamera() async {
        let provider = FakeCaptureProvider()
        let model = make(provider)
        await model.open()
        await model.refreshAuthorization()
        XCTAssertEqual(provider.started, ["built-in"])
    }

    func testCapturingHandsTheJPEGToThePhotoPipelineAsAFileThenCleansUp() async throws {
        let provider = FakeCaptureProvider()
        provider.captureResult = .success(Data("car-jpeg".utf8))
        let recorder = Recorder()
        let model = make(provider, recorder: recorder)
        await model.open()
        await model.capture()
        let attached = try XCTUnwrap(recorder.attached.first)
        XCTAssertEqual(attached.data, Data("car-jpeg".utf8))
        XCTAssertEqual(attached.url.pathExtension, "jpg")
        XCTAssertFalse(FileManager.default.fileExists(atPath: attached.url.path))
        XCTAssertTrue(model.isFinished)
        XCTAssertEqual(model.phase, .live)
    }

    func testASecondCaptureWhileOneIsInFlightIsIgnored() async {
        let provider = FakeCaptureProvider()
        let gate = CameraGate()
        addTeardownBlock { @MainActor in gate.open() }
        provider.beforeCapture = { await gate.wait() }
        let recorder = Recorder()
        let model = make(provider, recorder: recorder)
        await model.open()
        let first = Task { await model.capture() }
        await gate.waitUntilWaiting("the capture to be in flight")
        XCTAssertTrue(model.isCapturing)
        XCTAssertNotNil(model.captureBlocker)
        await model.capture()
        gate.open()
        await first.value
        XCTAssertEqual(provider.captureCount, 1)
        XCTAssertEqual(recorder.attached.count, 1)
    }

    func testACaptureErrorIsShownAndTheCameraStaysLive() async {
        let provider = FakeCaptureProvider()
        provider.captureResult = .failure(FakeCaptureError(reason: "Sensor busy"))
        let recorder = Recorder()
        let model = make(provider, recorder: recorder)
        await model.open()
        await model.capture()
        XCTAssertEqual(model.message, "The photo could not be taken: Sensor busy")
        XCTAssertEqual(model.phase, .live)
        XCTAssertFalse(model.isFinished)
        XCTAssertTrue(recorder.attached.isEmpty)
    }

    func testAPhotoThePipelineRejectsKeepsTheSheetOpenWithItsReason() async throws {
        let provider = FakeCaptureProvider()
        let recorder = Recorder()
        recorder.failure = "That image is too small."
        let model = make(provider, recorder: recorder)
        await model.open()
        await model.capture()
        XCTAssertEqual(model.message, "That image is too small.")
        XCTAssertFalse(model.isFinished)
        let url = try XCTUnwrap(recorder.attached.first?.url)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testCaptureDoesNothingWithoutALiveCamera() async {
        let provider = FakeCaptureProvider(authorization: .denied)
        let model = make(provider)
        await model.open()
        await model.capture()
        XCTAssertEqual(provider.captureCount, 0)
    }

    func testClosingStopsTheCameraAndDropsAnInFlightCapture() async {
        let provider = FakeCaptureProvider()
        let gate = CameraGate()
        addTeardownBlock { @MainActor in gate.open() }
        provider.beforeCapture = { await gate.wait() }
        let recorder = Recorder()
        let model = make(provider, recorder: recorder)
        await model.open()
        let capturing = Task { await model.capture() }
        await gate.waitUntilWaiting("the capture to be in flight")
        model.close()
        XCTAssertEqual(provider.stopCount, 1)
        gate.open()
        await capturing.value
        XCTAssertTrue(recorder.attached.isEmpty)
        XCTAssertFalse(model.isFinished)
    }

    func testAnUnplugDuringCaptureDropsTheStalePhotoAndKeepsCaptureBusyUntilItReturns() async {
        let provider = FakeCaptureProvider(cameras: [FakeCaptureProvider.builtIn, FakeCaptureProvider.usb])
        let gate = CameraGate()
        addTeardownBlock { @MainActor in gate.open() }
        let recorder = Recorder()
        let model = make(provider, recorder: recorder)
        await model.open()
        await model.select("usb-1")
        provider.beforeCapture = { await gate.wait() }
        let first = Task { await model.capture() }
        await gate.waitUntilWaiting("the capture to be in flight")

        provider.unplug("usb-1")
        await model.pendingRefresh?.value
        XCTAssertEqual(model.phase, .live)
        XCTAssertTrue(model.isCapturing)
        XCTAssertNotNil(model.captureBlocker)
        await model.capture()
        XCTAssertEqual(provider.captureCount, 1)

        gate.open()
        await first.value
        XCTAssertTrue(recorder.attached.isEmpty)
        XCTAssertFalse(model.isFinished)
        XCTAssertFalse(model.isCapturing)
        XCTAssertEqual(model.message, "The camera changed. Take the photo again.")
        provider.beforeCapture = {}
        await model.capture()
        XCTAssertEqual(provider.captureCount, 2)
        XCTAssertTrue(model.isFinished)
    }

    func testAnUnplugWhileSavingStillFinishesThatPhotoAndBlocksASecondCapture() async {
        let provider = FakeCaptureProvider(cameras: [FakeCaptureProvider.builtIn, FakeCaptureProvider.usb])
        let gate = CameraGate()
        addTeardownBlock { @MainActor in gate.open() }
        let model = CameraSheetModel(provider: provider) { _ in
            await gate.wait()
            return nil
        }
        await model.open()
        await model.select("usb-1")
        let first = Task { await model.capture() }
        await gate.waitUntilWaiting("the photo to be inside the save callback")
        XCTAssertEqual(provider.captureCount, 1)
        XCTAssertTrue(model.isCapturing)

        provider.unplug("usb-1")
        await model.pendingRefresh?.value
        XCTAssertEqual(model.phase, .live)
        await model.capture()
        XCTAssertEqual(provider.captureCount, 1)

        gate.open()
        await first.value
        XCTAssertTrue(model.isFinished)
        XCTAssertFalse(model.isCapturing)
    }

    func testClosingTwiceStopsTheCameraOnce() async {
        let provider = FakeCaptureProvider()
        let model = make(provider)
        await model.open()
        model.close()
        model.close()
        XCTAssertEqual(provider.stopCount, 1)
    }
}

@MainActor
final class CameraGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var arrivalWaiters: [UUID: CheckedContinuation<Bool, Never>] = [:]

    func open() {
        isOpen = true
        for waiter in waiters { waiter.resume() }
        waiters = []
    }

    func wait() async {
        if isOpen { return }
        for arrival in arrivalWaiters.values { arrival.resume(returning: true) }
        arrivalWaiters = [:]
        await withCheckedContinuation { waiters.append($0) }
    }

    /// Whether a task is parked at the gate; a timeout opens the gate so the parked task is not leaked.
    func waitingWithin(_ timeout: Duration) async -> Bool {
        if !waiters.isEmpty { return true }
        let id = UUID()
        let timer = Task {
            try? await Task.sleep(for: timeout)
            self.arrivalWaiters.removeValue(forKey: id)?.resume(returning: false)
        }
        let arrived = await withCheckedContinuation { arrivalWaiters[id] = $0 }
        timer.cancel()
        if !arrived { open() }
        return arrived
    }

    func waitUntilWaiting(
        _ what: String, timeout: Duration = BoundedWait.defaultTimeout,
        file: StaticString = #filePath, line: UInt = #line
    ) async {
        if await !waitingWithin(timeout) {
            XCTFail(WaitTimeout(what: what, timeout: timeout).description, file: file, line: line)
        }
    }
}
