@preconcurrency import AVFoundation
import Foundation

@MainActor
final class AVCaptureProvider: NSObject, CaptureProviding {
    static let deviceTypes: [AVCaptureDevice.DeviceType] = [
        .builtInWideAngleCamera, .external, .continuityCamera,
    ]

    let session = AVCaptureSession()
    var onCamerasChanged: (@MainActor () -> Void)?
    var onSessionEnded: (@MainActor (String) -> Void)?

    private let driver: CameraSessionDriver
    private let discovery = AVCaptureDevice.DiscoverySession(
        deviceTypes: AVCaptureProvider.deviceTypes, mediaType: .video, position: .unspecified)
    private var observers: [NSObjectProtocol] = []
    private var devicesObservation: NSKeyValueObservation?

    override init() {
        driver = CameraSessionDriver(backend: AVSessionBackend(session: session))
        super.init()
        observe()
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    var authorization: CameraAuthorization {
        CameraAuthorization(statusRawValue: AVCaptureDevice.authorizationStatus(for: .video).rawValue)
    }

    func requestAccess() async -> CameraAuthorization {
        _ = await AVCaptureDevice.requestAccess(for: .video)
        return authorization
    }

    func cameras() -> [CameraInfo] {
        discovery.devices.map { device in
            let kind: CameraKind =
                switch device.deviceType {
                case .external: .external
                case .continuityCamera: .continuity
                default: .builtIn
                }
            return CameraInfo(
                id: device.uniqueID, name: device.localizedName, kind: kind, isSuspended: device.isSuspended)
        }
    }

    func start(cameraID: String) async throws {
        try await driver.start(deviceID: cameraID)
    }

    func stop() {
        driver.stop()
    }

    func capture() async throws -> Data {
        try await driver.capture()
    }

    private func observe() {
        let center = NotificationCenter.default
        let changes: [Notification.Name] = [
            AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification,
        ]
        for name in changes {
            observers.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.onCamerasChanged?() }
                })
        }
        devicesObservation = discovery.observe(\.devices, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in self?.onCamerasChanged?() }
        }
        let endings: [(Notification.Name, String)] = [
            (AVCaptureSession.wasInterruptedNotification, "Another app is using the camera."),
            (AVCaptureSession.runtimeErrorNotification, "The camera reported an error."),
        ]
        for (name, reason) in endings {
            observers.append(
                center.addObserver(forName: name, object: session, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.onSessionEnded?(reason) }
                })
        }
    }
}

/// Touched only on the driver's queue.
private final class AVSessionBackend: CaptureSessionBackend, @unchecked Sendable {
    private let session: AVCaptureSession
    private let photoOutput = AVCapturePhotoOutput()
    private var device: AVCaptureDevice?

    init(session: AVCaptureSession) { self.session = session }

    var isRunning: Bool { session.isRunning }

    func configure() {
        session.beginConfiguration()
        session.sessionPreset = .photo
        if session.canAddOutput(photoOutput) { session.addOutput(photoOutput) }
        session.commitConfiguration()
    }

    func setInput(deviceID: String?) throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        for stale in session.inputs { session.removeInput(stale) }
        device = nil
        guard let deviceID else { return }
        guard let camera = AVCaptureDevice(uniqueID: deviceID) else { throw CaptureError.cameraGone }
        let input = try AVCaptureDeviceInput(device: camera)
        guard session.canAddInput(input) else { throw CaptureError.cannotUseCamera(camera.localizedName) }
        session.addInput(input)
        device = camera
        if let largest = Self.largest(camera.activeFormat.supportedMaxPhotoDimensions, within: nil) {
            photoOutput.maxPhotoDimensions = largest
        }
    }

    func setRunning(_ running: Bool) {
        if running, !session.isRunning {
            session.startRunning()
        } else if !running, session.isRunning {
            session.stopRunning()
        }
    }

    func capturePhoto(completion: @escaping @Sendable (Result<Data, Error>) -> Void) {
        guard let device else { return completion(.failure(CaptureError.cameraGone)) }
        let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
        let limit = photoOutput.maxPhotoDimensions
        if let size = Self.largest(device.activeFormat.supportedMaxPhotoDimensions, within: limit) {
            settings.maxPhotoDimensions = size
        }
        let delegate = PhotoDelegate(OnceCompletion(completion))
        photoOutput.capturePhoto(with: settings, delegate: delegate)
    }

    private static func largest(_ sizes: [CMVideoDimensions], within limit: CMVideoDimensions?)
        -> CMVideoDimensions?
    {
        sizes
            .filter { size in limit.map { size.width <= $0.width && size.height <= $0.height } ?? true }
            .max { Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height) }
    }
}

private final class PhotoDelegate: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var outcome = PhotoCaptureOutcome()
    private let completion: OnceCompletion<Data>
    private var keepAlive: PhotoDelegate?

    init(_ completion: OnceCompletion<Data>) {
        self.completion = completion
        super.init()
        keepAlive = self
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?
    ) {
        let data = photo.fileDataRepresentation()
        lock.withLock { outcome.processed(data: data, error: error) }
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
        error: Error?
    ) {
        let result = lock.withLock { outcome.terminal(error: error) }
        completion.finish(result)
        keepAlive = nil
    }
}
