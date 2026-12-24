import DerbyCore
import DerbyEngine
import DerbyTimer
import Foundation
import XCTest

@testable import DerbyApp

@MainActor
final class TimerUSBTests: XCTestCase {
    private let wire = "A=3.001! B=3.002\" C=0.000\r\n"

    func testChoosingUSBOpensTheSelectedPortWithTheEventProfilesSerialSettings() async throws {
        try await withSettingsFixture { f in
            var profile = BuiltInTimerProfiles.fastTrack
            profile.serial = SerialSettings(baudRate: 19200, dataBits: 7, parity: .even, stopBits: 2)
            let source = LinkSource()
            let hub = try makeUSBHub(f, source: source, profile: profile, port: "/dev/cu.usbserial-7")
            try await hub.select(.usb)
            XCTAssertEqual(hub.choice, .usb)
            XCTAssertEqual(source.paths, ["/dev/cu.usbserial-7"])
            XCTAssertEqual(source.latest?.opens, [profile.serial])
            await waitUntil { f.engine.timerState.connection == .connected(model: nil) }
        }
    }

    func testChoosingUSBNeedsAPortAndAProfile() async throws {
        try await withSettingsFixture { f in
            let source = LinkSource()
            let noPort = try makeUSBHub(f, source: source, port: nil)
            do {
                try await noPort.select(.usb)
                XCTFail("expected a failure")
            } catch { XCTAssertEqual(error as? TimerSwitchError, .noPort) }
            let noProfile = try makeUSBHub(f, source: source, profile: nil)
            try f.engine.updateTimerSettings { $0.profile = nil }
            do {
                try await noProfile.select(.usb)
                XCTFail("expected a failure")
            } catch { XCTAssertEqual(error as? TimerSwitchError, .noProfile) }
            XCTAssertEqual(noProfile.choice, .manual)
            XCTAssertTrue(source.paths.isEmpty)
        }
    }

    func testABusyPortFailsTheSwitchWithATypedErrorAndRemediation() async throws {
        try await withSettingsFixture { f in
            let source = LinkSource()
            try f.engine.updateTimerSettings { $0.profile = BuiltInTimerProfiles.fastTrack }
            let failing = TimerHub(
                engine: f.engine, scheduler: ManualScheduler(),
                makeLink: { path in
                    let link = source.make(path)
                    link.failOpens(with: EBUSY)
                    return link
                })
            failing.selectSerialPort("/dev/cu.usbserial-1")
            do {
                try await failing.select(.usb)
                XCTFail("expected a failure")
            } catch {
                XCTAssertEqual(error as? TimerSwitchError, .serial(.openFailed(code: EBUSY)))
                XCTAssertEqual(TimerMessages.text(for: error), SerialFailure.busy.message)
            }
            XCTAssertEqual(failing.choice, .manual)
            XCTAssertEqual(f.engine.timerState.connection, .detached)
            XCTAssertEqual(source.latest?.closes, 1)
        }
    }

    func testBytesFromThePortAreLoggedAndCountedByTheConnectionTest() async throws {
        try await withSettingsFixture { f in
            let scheduler = ManualScheduler()
            let source = LinkSource()
            let hub = try makeUSBHub(f, source: source, scheduler: scheduler)
            let model = makeModel(hub)
            try await hub.select(.usb)
            await model.testConnection()
            await waitUntil { f.engine.timerState.connection == .connected(model: nil) }
            source.latest?.inject(wire)
            let stored = await eventually {
                ((try? f.engine.store.timerBytesReceived(after: 0)) ?? 0) == self.wire.utf8.count
            }
            XCTAssertTrue(stored)
            await scheduler.advance(seconds: TimerScreenModel.connectionTestSeconds)
            XCTAssertEqual(
                model.connectionTest,
                .finished(ConnectionTestReport(link: .connected(model: nil), bytesReceived: wire.utf8.count)))
        }
    }

    func testDisconnectingClosesThePortAndChoosingAgainOpensAFreshLink() async throws {
        try await withSettingsFixture { f in
            let source = LinkSource()
            let hub = try makeUSBHub(f, source: source)
            try await hub.select(.usb)
            let link = try XCTUnwrap(source.latest)
            try await hub.select(.manual)
            let closed = await eventually { link.closes == 1 }
            XCTAssertTrue(closed)
            XCTAssertEqual(f.engine.timerState.connection, .detached)
            try await hub.select(.usb)
            XCTAssertEqual(source.paths.count, 2)
            XCTAssertEqual(source.latest?.opens.count, 1)
        }
    }

    func testAnUnplugShowsDisconnectedAndRetriesEveryTwoSecondsUntilThePortReturns() async throws {
        try await withSettingsFixture { f in
            let scheduler = ManualScheduler()
            let source = LinkSource()
            let hub = try makeUSBHub(f, source: source, scheduler: scheduler)
            try await hub.select(.usb)
            let link = try XCTUnwrap(source.latest)
            link.inject(.removed)
            await waitUntil { f.engine.timerState.connection == .disconnected(reason: "Device removed") }
            XCTAssertEqual(scheduler.pendingDelays, [RaceEngine.reconnectDelaySeconds])
            link.failOpens(with: ENOENT)
            await scheduler.advance(seconds: 2)
            XCTAssertEqual(f.engine.timerState.connection, .disconnected(reason: "Device removed"))
            XCTAssertEqual(scheduler.pendingDelays, [2])
            link.failOpens(with: nil)
            await scheduler.advance(seconds: 2)
            await waitUntil { f.engine.timerState.connection == .connected(model: nil) }
        }
    }

    func testAnArmedHeatKeepsTheUSBChoiceBlockedAndOpensNothing() async throws {
        try await withSettingsFixture { f in
            try f.addHeat(status: .armed)
            let source = LinkSource()
            let hub = try makeUSBHub(f, source: source)
            do {
                try await hub.select(.usb)
                XCTFail("expected a failure")
            } catch { XCTAssertEqual(error as? TimerSwitchError, .blocked(hub.switchBlockedReason ?? "")) }
            XCTAssertTrue(source.paths.isEmpty)
        }
    }

    func testTheCaptureLinkUsesTheSelectedPortOnly() async throws {
        try await withSettingsFixture { f in
            let source = LinkSource()
            let hub = try makeUSBHub(f, source: source, port: nil)
            XCTAssertNil(hub.makeCaptureLink())
            hub.selectSerialPort("/dev/cu.usbmodem-3")
            XCTAssertNotNil(hub.makeCaptureLink())
            XCTAssertEqual(source.paths, ["/dev/cu.usbmodem-3"])
        }
    }

    func testPortsExcludeSystemPortsUntilOverriddenAndRefreshFindsNewOnes() async throws {
        try await withSettingsFixture { f in
            let hub = try makeUSBHub(f, source: LinkSource(), port: nil)
            let model = makeModel(
                hub, ports: FixedPorts(names: ["/dev/cu.usbserial-1"], systemNames: ["/dev/cu.debug-console"]))
            XCTAssertEqual(model.detectedPorts, ["/dev/cu.usbserial-1"])
            model.setShowSystemPorts(true)
            XCTAssertEqual(model.detectedPorts, ["/dev/cu.debug-console", "/dev/cu.usbserial-1"])
        }
    }

    func testASingleDetectedPortIsSelectedAndSeveralAreLeftToTheOperator() async throws {
        try await withSettingsFixture { f in
            let one = makeModel(
                try makeUSBHub(f, source: LinkSource(), port: nil),
                ports: FixedPorts(names: ["/dev/cu.usbserial-1"]))
            XCTAssertEqual(one.selectedPort, "/dev/cu.usbserial-1")
            let two = makeModel(
                try makeUSBHub(f, source: LinkSource(), port: nil),
                ports: FixedPorts(names: ["/dev/cu.usbserial-1", "/dev/cu.usbserial-2"]))
            XCTAssertNil(two.selectedPort)
            XCTAssertNotNil(two.serialUnavailableReason)
            two.selectPort("/dev/cu.usbserial-2")
            XCTAssertEqual(two.selectedPort, "/dev/cu.usbserial-2")
            XCTAssertNil(two.serialUnavailableReason)
        }
    }

    func testTheUSBChoiceExplainsWhatIsMissing() async throws {
        try await withSettingsFixture { f in
            let none = makeModel(try makeUSBHub(f, source: LinkSource(), profile: nil, port: nil))
            let noProfile = try XCTUnwrap(none.serialUnavailableReason)
            XCTAssertTrue(noProfile.contains("profile"))
            try f.engine.updateTimerSettings { $0.profile = BuiltInTimerProfiles.fastTrack }
            let noPorts = makeModel(try makeUSBHub(f, source: LinkSource(), port: nil))
            XCTAssertTrue(try XCTUnwrap(noPorts.serialUnavailableReason).contains("Refresh"))
        }
    }

    func testRefreshingPortsPicksUpADeviceAndReportsAMissingChosenPort() async throws {
        try await withSettingsFixture { f in
            let lister = MutablePorts()
            let hub = try makeUSBHub(f, source: LinkSource(), port: nil)
            let model = makeModel(hub, ports: lister)
            XCTAssertTrue(model.detectedPorts.isEmpty)
            lister.names = ["/dev/cu.usbserial-1"]
            model.refreshPorts()
            XCTAssertEqual(model.detectedPorts, ["/dev/cu.usbserial-1"])
            XCTAssertEqual(model.selectedPort, "/dev/cu.usbserial-1")
            lister.names = []
            model.refreshPorts()
            XCTAssertEqual(model.selectedPort, "/dev/cu.usbserial-1")
            XCTAssertNotNil(model.serialUnavailableReason)
        }
    }

    func testSelectingUSBThroughTheModelConnectsAndDisconnectedStatesExplainThemselves() async throws {
        try await withSettingsFixture { f in
            let source = LinkSource()
            let hub = try makeUSBHub(f, source: source)
            let model = makeModel(hub, ports: FixedPorts(names: ["/dev/cu.usbserial-1"]))
            await model.select(.usb)
            XCTAssertNil(model.error)
            XCTAssertEqual(model.choice, .usb)
            XCTAssertEqual(model.connectionSummary, "Timer connected")
            source.latest?.inject(.removed)
            await waitUntil { f.engine.timerState.connection == .disconnected(reason: "Device removed") }
            XCTAssertEqual(model.connectionSummary, "Timer disconnected. Retrying.")
            let detail = try XCTUnwrap(model.connectionDetail)
            XCTAssertTrue(detail.contains("cable"))
        }
    }

    func testTheLabCapturesLiveFromTheSelectedPortWithTheDraftsSettingsOnlyWhileDetached() async throws {
        try await withSettingsFixture { f in
            let source = LinkSource()
            let hub = try makeUSBHub(f, source: source, port: nil)
            let model = makeModel(hub)
            let store = TimerProfileStore(directory: f.scratch.appendingPathComponent("lab-profiles"))
            let lab = model.makeLab(store: store)
            XCTAssertNotNil(lab.captureDisabledReason)
            hub.selectSerialPort("/dev/cu.usbserial-1")
            XCTAssertNil(lab.captureDisabledReason)
            await lab.startCapture()
            XCTAssertEqual(source.paths, ["/dev/cu.usbserial-1"])
            XCTAssertEqual(source.latest?.opens, [lab.draft.serial])
            source.latest?.inject(wire)
            for _ in 0..<50_000 where lab.capturedBytes.isEmpty {
                await lab.refreshCapture()
                await Task.yield()
            }
            await lab.stopCapture()
            XCTAssertEqual(lab.capturedBytes, Data(wire.utf8))
            XCTAssertEqual(source.latest?.closes, 1)
            try await hub.select(.usb)
            XCTAssertNotNil(lab.captureDisabledReason)
        }
    }
}

final class MutablePorts: SerialPortListing, @unchecked Sendable {
    private let lock = NSLock()
    private var _names: [String] = []
    var names: [String] {
        get { lock.withLock { _names } }
        set { lock.withLock { _names = newValue } }
    }
    func portNames(includeSystem: Bool) -> [String] { names }
}
