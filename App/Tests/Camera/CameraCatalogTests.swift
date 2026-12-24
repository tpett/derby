import XCTest

@testable import DerbyApp

final class CameraCatalogTests: XCTestCase {
    private func camera(_ id: String, _ name: String, _ kind: CameraKind, suspended: Bool = false) -> CameraInfo {
        CameraInfo(id: id, name: name, kind: kind, isSuspended: suspended)
    }

    func testBuiltInThenUSBThenIPhoneThenByName() {
        let list = CameraCatalog.pickable([
            camera("c", "Phone", .continuity), camera("b2", "Zed Cam", .external),
            camera("a", "Built-in", .builtIn), camera("b1", "alpha Cam", .external),
        ])
        XCTAssertEqual(list.map(\.id), ["a", "b1", "b2", "c"])
    }

    func testSuspendedAndDuplicateCamerasAreHidden() {
        let list = CameraCatalog.pickable([
            camera("a", "Built-in", .builtIn, suspended: true),
            camera("b", "Cam", .external), camera("b", "Cam again", .external),
        ])
        XCTAssertEqual(list.map(\.name), ["Cam"])
    }

    func testSelectionKeepsThePreviousCameraElseTakesTheFirstElseNone() {
        let list = [camera("a", "A", .builtIn), camera("b", "B", .external)]
        XCTAssertEqual(CameraCatalog.selection(in: list, previousID: "b"), "b")
        XCTAssertEqual(CameraCatalog.selection(in: list, previousID: "gone"), "a")
        XCTAssertNil(CameraCatalog.selection(in: [], previousID: "a"))
    }

    func testPickerTitlesNameTheKindOfCamera() {
        XCTAssertEqual(camera("a", "FaceTime HD Camera", .builtIn).pickerTitle, "FaceTime HD Camera (built-in)")
        XCTAssertEqual(camera("b", "Bench Webcam", .external).pickerTitle, "Bench Webcam (USB)")
        XCTAssertEqual(camera("c", "Pat's iPhone", .continuity).pickerTitle, "Pat's iPhone (iPhone)")
    }

    func testAuthorizationMapsTheSystemStatusAndOnlyAuthorizedCaptures() {
        XCTAssertEqual(CameraAuthorization(statusRawValue: 0), .notDetermined)
        XCTAssertEqual(CameraAuthorization(statusRawValue: 1), .restricted)
        XCTAssertEqual(CameraAuthorization(statusRawValue: 2), .denied)
        XCTAssertEqual(CameraAuthorization(statusRawValue: 3), .authorized)
        XCTAssertEqual(CameraAuthorization(statusRawValue: 99), .denied)
        XCTAssertTrue(CameraAuthorization.authorized.canCapture)
        XCTAssertFalse(CameraAuthorization.denied.canCapture)
    }
}
