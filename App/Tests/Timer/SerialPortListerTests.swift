import XCTest

@testable import DerbyApp

final class SerialPortListerTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appending(
            path: "derby-ports-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func makePorts() {
        for name in [
            "tty.usbserial-1", "cu.usbserial-2", "cu.Bluetooth-Incoming-Port", "cu.debug-console", "cu.usbmodem-1",
            "null",
        ] {
            FileManager.default.createFile(atPath: root.appending(path: name).path, contents: nil)
        }
    }

    func testOnlyUSBCalloutDevicesAreListedInNameOrder() {
        makePorts()
        XCTAssertEqual(
            DeviceDirectoryPorts(directory: root).portNames(includeSystem: false),
            [root.appending(path: "cu.usbmodem-1").path, root.appending(path: "cu.usbserial-2").path])
    }

    func testTheOverrideAlsoListsBluetoothAndDebugPorts() {
        makePorts()
        XCTAssertEqual(
            DeviceDirectoryPorts(directory: root).portNames(includeSystem: true),
            ["cu.Bluetooth-Incoming-Port", "cu.debug-console", "cu.usbmodem-1", "cu.usbserial-2"].map {
                root.appending(path: $0).path
            })
    }

    func testAMissingDirectoryListsNothing() {
        XCTAssertEqual(
            DeviceDirectoryPorts(directory: root.appending(path: "absent")).portNames(includeSystem: true), [])
    }
}
