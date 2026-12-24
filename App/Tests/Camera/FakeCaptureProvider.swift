import Foundation

@testable import DerbyApp

@MainActor
final class FakeCaptureProvider: CaptureProviding {
    var authorization: CameraAuthorization
    var accessGrantedOnRequest: Bool
    var available: [CameraInfo]
    var startFailures: [String: String] = [:]
    var captureResult: Result<Data, FakeCaptureError> = .success(Data("jpeg".utf8))
    var beforeStart: (String) async -> Void = { _ in }
    var beforeCapture: () async -> Void = {}

    private(set) var accessRequests = 0
    private(set) var started: [String] = []
    private(set) var stopCount = 0
    private(set) var captureCount = 0
    var onCamerasChanged: (@MainActor () -> Void)?
    var onSessionEnded: (@MainActor (String) -> Void)?

    init(
        authorization: CameraAuthorization = .authorized,
        accessGrantedOnRequest: Bool = true,
        cameras: [CameraInfo] = [FakeCaptureProvider.builtIn]
    ) {
        self.authorization = authorization
        self.accessGrantedOnRequest = accessGrantedOnRequest
        available = cameras
    }

    static let builtIn = CameraInfo(id: "built-in", name: "FaceTime HD Camera", kind: .builtIn, isSuspended: false)
    static let usb = CameraInfo(id: "usb-1", name: "Bench Webcam", kind: .external, isSuspended: false)
    static let phone = CameraInfo(id: "phone", name: "Pat's iPhone", kind: .continuity, isSuspended: false)

    func requestAccess() async -> CameraAuthorization {
        accessRequests += 1
        authorization = accessGrantedOnRequest ? .authorized : .denied
        return authorization
    }

    func cameras() -> [CameraInfo] { available }

    func start(cameraID: String) async throws {
        started.append(cameraID)
        await beforeStart(cameraID)
        if let reason = startFailures[cameraID] { throw FakeCaptureError(reason: reason) }
    }

    func stop() { stopCount += 1 }

    func capture() async throws -> Data {
        captureCount += 1
        await beforeCapture()
        return try captureResult.get()
    }

    func plugIn(_ camera: CameraInfo) {
        available.append(camera)
        onCamerasChanged?()
    }

    func unplug(_ id: String) {
        available.removeAll { $0.id == id }
        onCamerasChanged?()
    }
}

struct FakeCaptureError: Error, LocalizedError, Equatable {
    var reason: String
    var errorDescription: String? { reason }
}
