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

    func testOnlyCalloutDevicesAreListedInNameOrder() throws {
        for name in ["tty.usbserial-1", "cu.usbserial-2", "cu.Bluetooth-Incoming-Port", "null"] {
            FileManager.default.createFile(atPath: root.appending(path: name).path, contents: nil)
        }
        XCTAssertEqual(
            DeviceDirectoryPorts(directory: root).portNames(),
            [root.appending(path: "cu.Bluetooth-Incoming-Port").path, root.appending(path: "cu.usbserial-2").path])
    }

    func testAMissingDirectoryListsNothing() {
        XCTAssertEqual(DeviceDirectoryPorts(directory: root.appending(path: "absent")).portNames(), [])
    }
}
