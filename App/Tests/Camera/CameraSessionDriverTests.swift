import XCTest

@testable import DerbyApp

private final class FakeBackend: CaptureSessionBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var _input: String?
    private var _running = false
    private var _events: [String] = []
    private var _configureCount = 0
    var onSetInput: @Sendable (String?) -> Void = { _ in }
    var onStopped: @Sendable () -> Void = {}
    var setInputFailures: [String: Error] = [:]
    var photo: Result<Data, Error> = .success(Data("jpeg".utf8))

    var input: String? { lock.withLock { _input } }
    var running: Bool { lock.withLock { _running } }
    var events: [String] { lock.withLock { _events } }
    var configureCount: Int { lock.withLock { _configureCount } }
    var isRunning: Bool { running }

    func configure() { lock.withLock { _configureCount += 1 } }

    func setInput(deviceID: String?) throws {
        onSetInput(deviceID)
        if let id = deviceID, let failure = setInputFailures[id] { throw failure }
        lock.withLock {
            _input = deviceID
            _events.append("input:\(deviceID ?? "nil")")
        }
    }

    func setRunning(_ running: Bool) {
        lock.withLock {
            _running = running
            _events.append("run:\(running)")
        }
        if !running { onStopped() }
    }

    func capturePhoto(completion: @escaping @Sendable (Result<Data, Error>) -> Void) {
        completion(photo)
    }
}

private final class Results: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Result<Void, Error>] = [:]
    func set(_ key: String, _ value: Result<Void, Error>) { lock.withLock { values[key] = value } }
    subscript(key: String) -> Result<Void, Error>? { lock.withLock { values[key] } }
}

final class CameraSessionDriverTests: XCTestCase {
    func testTheSessionIsConfiguredOnceBeforeAnyStart() {
        let backend = FakeBackend()
        let driver = CameraSessionDriver(backend: backend)
        let started = expectation(description: "started")
        driver.start(deviceID: "a") { _ in started.fulfill() }
        wait(for: [started], timeout: 5)
        XCTAssertEqual(backend.configureCount, 1)
        XCTAssertEqual(backend.events.first, "input:a")
    }

    func testOverlappingStartsLeaveOnlyTheNewestInputRunning() {
        let backend = FakeBackend()
        let entered = expectation(description: "first start entered")
        let release = DispatchSemaphore(value: 0)
        backend.onSetInput = { id in
            guard id == "a" else { return }
            entered.fulfill()
            release.wait()
        }
        let driver = CameraSessionDriver(backend: backend)
        let results = Results()
        let doneA = expectation(description: "a done")
        let doneB = expectation(description: "b done")
        driver.start(deviceID: "a") {
            results.set("a", $0)
            doneA.fulfill()
        }
        wait(for: [entered], timeout: 5)
        driver.start(deviceID: "b") {
            results.set("b", $0)
            doneB.fulfill()
        }
        release.signal()
        wait(for: [doneA, doneB], timeout: 5)
        if case .failure(let error)? = results["a"] {
            XCTAssertTrue(error is CancellationError)
        } else {
            XCTFail("the superseded start should be cancelled")
        }
        if case .success? = results["b"] {} else { XCTFail("the newest start should succeed") }
        XCTAssertEqual(backend.input, "b")
        XCTAssertTrue(backend.running)
    }

    func testStoppingWhileAStartIsQueuedNeverLeavesTheSessionRunning() {
        let backend = FakeBackend()
        let entered = expectation(description: "start entered")
        let release = DispatchSemaphore(value: 0)
        backend.onSetInput = { id in
            guard id == "a" else { return }
            entered.fulfill()
            release.wait()
        }
        let driver = CameraSessionDriver(backend: backend)
        let done = expectation(description: "start done")
        let stopped = expectation(description: "stopped")
        let results = Results()
        driver.start(deviceID: "a") {
            results.set("a", $0)
            done.fulfill()
        }
        wait(for: [entered], timeout: 5)
        driver.stop { stopped.fulfill() }
        release.signal()
        wait(for: [done, stopped], timeout: 5)
        if case .failure(let error)? = results["a"] {
            XCTAssertTrue(error is CancellationError)
        } else {
            XCTFail("a start overtaken by stop should be cancelled")
        }
        XCTAssertNil(backend.input)
        XCTAssertFalse(backend.running)
        XCTAssertFalse(backend.events.contains("run:true"))
    }

    func testAStartThatCannotUseTheCameraFailsAndLeavesTheSessionStopped() {
        let backend = FakeBackend()
        backend.setInputFailures["a"] = CaptureError.cannotUseCamera("A")
        let driver = CameraSessionDriver(backend: backend)
        let done = expectation(description: "done")
        let results = Results()
        driver.start(deviceID: "a") {
            results.set("a", $0)
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
        if case .failure? = results["a"] {} else { XCTFail("expected a failure") }
        XCTAssertFalse(backend.running)
    }

    func testStoppingTwiceAndWithoutEverStartingIsHarmless() {
        let backend = FakeBackend()
        let driver = CameraSessionDriver(backend: backend)
        let first = expectation(description: "first")
        let second = expectation(description: "second")
        driver.stop { first.fulfill() }
        driver.stop { second.fulfill() }
        wait(for: [first, second], timeout: 5)
        XCTAssertFalse(backend.running)
        XCTAssertNil(backend.input)
    }

    func testReleasingTheDriverStopsTheSession() {
        let backend = FakeBackend()
        let stopped = expectation(description: "stopped")
        stopped.assertForOverFulfill = false
        backend.onStopped = { stopped.fulfill() }
        var driver: CameraSessionDriver? = CameraSessionDriver(backend: backend)
        let started = expectation(description: "started")
        driver?.start(deviceID: "a") { _ in started.fulfill() }
        wait(for: [started], timeout: 5)
        XCTAssertTrue(backend.running)
        driver = nil
        wait(for: [stopped], timeout: 5)
        XCTAssertFalse(backend.running)
        XCTAssertNil(backend.input)
    }

    func testCaptureNeedsARunningSession() async throws {
        let backend = FakeBackend()
        let driver = CameraSessionDriver(backend: backend)
        do {
            _ = try await driver.capture()
            XCTFail("capture should refuse while stopped")
        } catch {
            XCTAssertEqual(error as? CaptureError, .notRunning)
        }
        try await driver.start(deviceID: "a")
        let data = try await driver.capture()
        XCTAssertEqual(data, Data("jpeg".utf8))
    }
}

final class PhotoCaptureOutcomeTests: XCTestCase {
    private struct Failure: Error, Equatable {}

    func testProcessedDataWinsOverALaterTerminalError() throws {
        var outcome = PhotoCaptureOutcome()
        outcome.processed(data: Data("x".utf8), error: nil)
        XCTAssertEqual(try outcome.terminal(error: Failure()).get(), Data("x".utf8))
    }

    func testAProcessingErrorIsKeptWhenNoDataArrived() {
        var outcome = PhotoCaptureOutcome()
        outcome.processed(data: nil, error: Failure())
        XCTAssertThrowsError(try outcome.terminal(error: nil).get()) {
            XCTAssertEqual($0 as? Failure, Failure())
        }
    }

    func testATerminalErrorWithNothingProcessedIsReported() {
        let outcome = PhotoCaptureOutcome()
        XCTAssertThrowsError(try outcome.terminal(error: Failure()).get()) {
            XCTAssertEqual($0 as? Failure, Failure())
        }
    }

    func testFinishingWithNothingAtAllReportsNoPhotoData() {
        let outcome = PhotoCaptureOutcome()
        XCTAssertThrowsError(try outcome.terminal(error: nil).get()) {
            XCTAssertEqual($0 as? CaptureError, .noPhotoData)
        }
    }

    func testACompletionRunsExactlyOnce() {
        var calls = 0
        let once = OnceCompletion<Int> { _ in calls += 1 }
        once.finish(.success(1))
        once.finish(.success(2))
        XCTAssertEqual(calls, 1)
    }
}
