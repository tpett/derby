@preconcurrency import AVFoundation
import Foundation

/// The only AVFoundation code in the sheet. Not unit-tested: no camera exists in CI, so the
/// owner checks it by hand (docs/spikes/m0-4a-camera.md).
@MainActor
final class AVCaptureProvider: NSObject, CaptureProviding {
    static let deviceTypes: [AVCaptureDevice.DeviceType] = [
        .builtInWideAngleCamera, .external, .continuityCamera,
    ]

    let session = AVCaptureSession()
    var onCamerasChanged: (@MainActor () -> Void)?
    var onSessionEnded: (@MainActor (String) -> Void)?

    private let photoOutput = AVCapturePhotoOutput()
    private let discovery = AVCaptureDevice.DiscoverySession(
        deviceTypes: AVCaptureProvider.deviceTypes, mediaType: .video, position: .unspecified)
    private let sessionQueue = DispatchQueue(label: "app.derby.camera.session")
    private let generations = CaptureGeneration()
    private var input: AVCaptureDeviceInput?
    private var observers: [NSObjectProtocol] = []
    private var devicesObservation: NSKeyValueObservation?

    override init() {
        super.init()
        session.sessionPreset = .photo
        if session.canAddOutput(photoOutput) { session.addOutput(photoOutput) }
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
        guard let device = discovery.devices.first(where: { $0.uniqueID == cameraID }) else {
            throw CaptureError.cameraGone
        }
        let generation = generations.advance()
        let session = session
        let output = photoOutput
        let previous = input
        input = nil
        let generations = generations
        let added: AVCaptureDeviceInput = try await withCheckedThrowingContinuation { continuation in
            sessionQueue.async {
                session.beginConfiguration()
                if let previous { session.removeInput(previous) }
                let result = Result<AVCaptureDeviceInput, Error> {
                    let newInput = try AVCaptureDeviceInput(device: device)
                    guard session.canAddInput(newInput) else {
                        throw CaptureError.cannotUseCamera(device.localizedName)
                    }
                    session.addInput(newInput)
                    if let largest = device.activeFormat.supportedMaxPhotoDimensions.max(by: {
                        Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height)
                    }) {
                        output.maxPhotoDimensions = largest
                    }
                    return newInput
                }
                session.commitConfiguration()
                if case .success = result, generations.current == generation {
                    if !session.isRunning { session.startRunning() }
                } else if session.isRunning {
                    session.stopRunning()
                }
                continuation.resume(with: result)
            }
        }
        if generations.current == generation { input = added }
    }

    func stop() {
        _ = generations.advance()
        let session = session
        let previous = input
        input = nil
        sessionQueue.async {
            if session.isRunning { session.stopRunning() }
            session.beginConfiguration()
            if let previous { session.removeInput(previous) }
            session.commitConfiguration()
        }
    }

    func capture() async throws -> Data {
        guard let device = input?.device else { throw CaptureError.cameraGone }
        let output = photoOutput
        let session = session
        return try await withCheckedThrowingContinuation { continuation in
            sessionQueue.async {
                guard session.isRunning else {
                    continuation.resume(throwing: CaptureError.notRunning)
                    return
                }
                let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
                let limit = output.maxPhotoDimensions
                if let size = device.activeFormat.supportedMaxPhotoDimensions
                    .filter({ $0.width <= limit.width && $0.height <= limit.height })
                    .max(by: { Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height) })
                {
                    settings.maxPhotoDimensions = size
                }
                let delegate = PhotoDelegate(continuation: continuation)
                output.capturePhoto(with: settings, delegate: delegate)
            }
        }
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

enum CaptureError: Error, LocalizedError {
    case cameraGone, notRunning, noPhotoData
    case cannotUseCamera(String)

    var errorDescription: String? {
        switch self {
        case .cameraGone: "The camera is no longer connected."
        case .notRunning: "The camera is not running."
        case .noPhotoData: "The camera returned no image."
        case .cannotUseCamera(let name): "Derby cannot use \(name)."
        }
    }
}

private final class PhotoDelegate: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    private var continuation: CheckedContinuation<Data, Error>?
    private var keepAlive: PhotoDelegate?

    init(continuation: CheckedContinuation<Data, Error>) {
        self.continuation = continuation
        super.init()
        keepAlive = self
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?
    ) {
        defer { keepAlive = nil }
        if let error {
            continuation?.resume(throwing: error)
        } else if let data = photo.fileDataRepresentation() {
            continuation?.resume(returning: data)
        } else {
            continuation?.resume(throwing: CaptureError.noPhotoData)
        }
        continuation = nil
    }
}

private final class CaptureGeneration: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    var current: Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func advance() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }
}
