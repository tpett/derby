import AppKit
import DerbyTimer
import XCTest

@testable import DerbyApp

@MainActor
final class TimerLabViewHostTests: XCTestCase {
    private let size = CGSize(width: 1240, height: 1000)

    private final class Links {
        private(set) var made: [CaptureLink] = []

        func next() -> CaptureLink {
            let link = CaptureLink()
            made.append(link)
            return link
        }
    }

    private func lab(_ f: SettingsFixture, links: Links) -> TimerLabModel {
        let hub = makeHub(f)
        hub.selectSerialPort("/dev/cu.usbserial-1")
        let model = TimerLabModel(
            hub: hub, store: TimerProfileStore(directory: f.scratch.appendingPathComponent("profiles")),
            makeCaptureLink: { links.next() })
        model.select(BuiltInTimerProfiles.dtx000.id)
        return model
    }

    private func shows(_ text: String, in hosted: HostedWindow) -> Bool {
        hosted.pass()
        return AccessibilityTree.elements(in: hosted.host).contains { $0.text.contains(text) }
    }

    func testLiveCaptureShowsInjectedBytesAndDismissingTheScreenStopsTheDriver() async throws {
        try await withSettingsFixture { f in
            let links = Links()
            let model = lab(f, links: links)
            await HostedWindow.with(TimerLabView(model: model), size: size, styleMask: [.titled], isKey: true) {
                hosted in
                XCTAssertTrue(
                    AccessibilityTree.press("Capture from timer", in: hosted.host),
                    "\(AccessibilityTree.elements(in: hosted.host).filter { $0.role == "AXButton" })")
                await waitUntil("the capture to open the port") { model.isCapturing }
                guard !links.made.isEmpty else { return XCTFail("no capture link was made") }
                XCTAssertEqual(links.made.map(\.opens), [[BuiltInTimerProfiles.dtx000.serial]])

                links.made[0].inject("1 3.100 2 3.200\r\n")
                await waitPolling("the refresh to show the bytes on screen") { shows("3.100", in: hosted) }
                XCTAssertEqual(links.made[0].closes, 0)
            }
            await waitUntil("dismissing the screen to stop the capture") { model.captureState == .stopped }
            await waitUntil("the stopped capture to be parsed") { model.report.heats.count == 1 }
            XCTAssertEqual(links.made[0].closes, 1)
            XCTAssertEqual(model.capturedBytes, Data("1 3.100 2 3.200\r\n".utf8))
        }
    }

    func testReopeningTheScreenCapturesAgainFromAFreshSession() async throws {
        try await withSettingsFixture { f in
            let links = Links()
            let model = lab(f, links: links)
            for round in 1...2 {
                await HostedWindow.with(
                    TimerLabView(model: model), size: size, styleMask: [.titled], isKey: true
                ) { hosted in
                    XCTAssertTrue(
                        AccessibilityTree.press("Capture from timer", in: hosted.host),
                        "\(AccessibilityTree.elements(in: hosted.host).filter { $0.role == "AXButton" })")
                    await waitUntil("capture \(round) to open the port") { model.isCapturing }
                    guard links.made.count == round else { return XCTFail("capture \(round) made no link") }
                    links.made[round - 1].inject("\(round) 3.\(round)00\r\n")
                    await waitPolling("the refresh to show capture \(round)") { shows("3.\(round)00", in: hosted) }
                }
                await waitUntil("capture \(round) to stop on dismissal") { model.captureState == .stopped }
            }
            XCTAssertEqual(
                links.made.map(\.opens), [[BuiltInTimerProfiles.dtx000.serial], [BuiltInTimerProfiles.dtx000.serial]])
            XCTAssertEqual(links.made.map(\.closes), [1, 1])
            XCTAssertEqual(model.capturedBytes, Data("2 3.200\r\n".utf8))
        }
    }
}
