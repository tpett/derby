import Foundation

@MainActor
protocol CaptureProviding: AnyObject {
    var authorization: CameraAuthorization { get }
    func requestAccess() async -> CameraAuthorization
    func cameras() -> [CameraInfo]
    func start(cameraID: String) async throws
    func stop()
    /// JPEG data of one full-resolution photo.
    func capture() async throws -> Data

    var onCamerasChanged: (@MainActor () -> Void)? { get set }
    /// Called with a reason when a running session stops by itself (unplugged, interrupted, runtime error).
    var onSessionEnded: (@MainActor (String) -> Void)? { get set }
}
