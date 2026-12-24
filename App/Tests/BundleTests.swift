import Security
import UniformTypeIdentifiers
import XCTest

final class BundleTests: XCTestCase {
    private var info: [String: Any] { Bundle.main.infoDictionary ?? [:] }

    func testTheTestBuildHasItsOwnBundleIdentifierSoItsWindowsCanBeToldApart() {
        XCTAssertEqual(Bundle.main.bundleIdentifier, "app.derby.Derby.test")
    }

    func testCameraKeysArePresent() {
        XCTAssertFalse((info["NSCameraUsageDescription"] as? String ?? "").isEmpty)
        XCTAssertEqual(info["NSCameraUseContinuityCameraDeviceType"] as? Bool, true)
    }

    func testTheSignedAppHoldsTheCameraEntitlementUnderHardenedRuntime() throws {
        let task = try XCTUnwrap(SecTaskCreateFromSelf(nil))
        let value = SecTaskCopyValueForEntitlement(task, "com.apple.security.device.camera" as CFString, nil)
        XCTAssertEqual(value as? Bool, true)
    }

    func testDerbyPackageTypeIsExported() throws {
        let types = try XCTUnwrap(info["UTExportedTypeDeclarations"] as? [[String: Any]])
        let derby = try XCTUnwrap(types.first { $0["UTTypeIdentifier"] as? String == "app.derby.event" })
        XCTAssertEqual(derby["UTTypeConformsTo"] as? [String], ["com.apple.package"])
        let spec = try XCTUnwrap(derby["UTTypeTagSpecification"] as? [String: Any])
        XCTAssertEqual(spec["public.filename-extension"] as? [String], ["derby"])
    }

    func testOpenSansIsBundled() throws {
        let app = Bundle.main
        XCTAssertNotNil(app.url(forResource: "OpenSans[wdth,wght]", withExtension: "ttf", subdirectory: "Fonts"))
        XCTAssertNotNil(app.url(forResource: "OFL", withExtension: "txt", subdirectory: "Fonts"))
        XCTAssertEqual(info["ATSApplicationFontsPath"] as? String, "Fonts")
    }
}
