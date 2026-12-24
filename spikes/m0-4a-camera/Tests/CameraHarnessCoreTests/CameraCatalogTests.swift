import Testing

@testable import CameraHarnessCore

@Suite struct CameraCatalogTests {
    private func cam(_ id: String, _ name: String, _ kind: CameraKind, suspended: Bool = false) -> CameraInfo {
        CameraInfo(id: id, name: name, kind: kind, isSuspended: suspended)
    }

    @Test func ordersBuiltInThenExternalThenContinuity() {
        let list = [
            cam("c", "Phone", .continuity),
            cam("e", "USB Cam", .external),
            cam("b", "FaceTime HD", .builtIn),
        ]
        #expect(CameraCatalog.pickable(list).map(\.id) == ["b", "e", "c"])
    }

    @Test func ordersByNameWithinKindThenId() {
        let list = [
            cam("2", "webcam b", .external),
            cam("3", "Webcam A", .external),
            cam("1", "webcam b", .external),
        ]
        #expect(CameraCatalog.pickable(list).map(\.id) == ["3", "1", "2"])
    }

    @Test func dropsSuspendedDevices() {
        let list = [cam("b", "Built-in", .builtIn, suspended: true), cam("e", "USB", .external)]
        #expect(CameraCatalog.pickable(list).map(\.id) == ["e"])
    }

    @Test func keepsFirstOfDuplicateIds() {
        let list = [cam("x", "First", .external), cam("x", "Second", .external)]
        #expect(CameraCatalog.pickable(list).map(\.name) == ["First"])
    }

    @Test func selectionKeepsPreviousWhenStillPresent() {
        let list = [cam("b", "Built-in", .builtIn), cam("e", "USB", .external)]
        #expect(CameraCatalog.selection(in: list, previousID: "e") == "e")
    }

    @Test func selectionFallsBackToFirstWhenPreviousUnplugged() {
        let list = [cam("b", "Built-in", .builtIn)]
        #expect(CameraCatalog.selection(in: list, previousID: "e") == "b")
        #expect(CameraCatalog.selection(in: list, previousID: nil) == "b")
    }

    @Test func selectionIsNilWithoutCameras() {
        #expect(CameraCatalog.selection(in: [], previousID: "e") == nil)
    }
}

@Suite struct CameraAuthorizationTests {
    @Test func mapsAVAuthorizationStatusRawValues() {
        #expect(CameraAuthorization(statusRawValue: 0) == .notDetermined)
        #expect(CameraAuthorization(statusRawValue: 1) == .restricted)
        #expect(CameraAuthorization(statusRawValue: 2) == .denied)
        #expect(CameraAuthorization(statusRawValue: 3) == .authorized)
    }

    @Test func unknownRawValueIsDenied() {
        #expect(CameraAuthorization(statusRawValue: 99) == .denied)
    }

    @Test func onlyAuthorizedMayCapture() {
        #expect(CameraAuthorization.authorized.canCapture)
        #expect(!CameraAuthorization.notDetermined.canCapture)
        #expect(!CameraAuthorization.denied.canCapture)
        #expect(!CameraAuthorization.restricted.canCapture)
    }

    @Test func deniedGuidanceNamesSystemSettings() {
        #expect(CameraAuthorization.denied.guidance.contains("System Settings"))
    }
}
