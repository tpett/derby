import Foundation

/// A capture session as the driver sees it. Every method runs on the driver's serial queue.
protocol CaptureSessionBackend: AnyObject, Sendable {
    var isRunning: Bool { get }
    func configure()
    /// Replaces whatever input is attached; nil removes it.
    func setInput(deviceID: String?) throws
    func setRunning(_ running: Bool)
    func capturePhoto(completion: @escaping @Sendable (Result<Data, Error>) -> Void)
}

/// Serializes session changes so that a newer start or a stop always wins over an older start.
final class CameraSessionDriver: @unchecked Sendable {
    private let backend: CaptureSessionBackend
    private let queue: DispatchQueue
    private let lock = NSLock()
    private var generation = 0

    init(
        backend: CaptureSessionBackend,
        queue: DispatchQueue = DispatchQueue(label: "app.derby.camera.session")
    ) {
        self.backend = backend
        self.queue = queue
        queue.async { backend.configure() }
    }

    deinit {
        let backend = backend
        queue.async { Self.tearDown(backend) }
    }

    func start(deviceID: String) async throws {
        try await withCheckedThrowingContinuation { continuation in
            start(deviceID: deviceID) { continuation.resume(with: $0) }
        }
    }

    func start(deviceID: String, completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        let mine = advance()
        queue.async { [self, backend] in
            guard isCurrent(mine) else { return completion(.failure(CancellationError())) }
            do {
                try backend.setInput(deviceID: deviceID)
            } catch {
                backend.setRunning(false)
                return completion(.failure(error))
            }
            guard isCurrent(mine) else { return completion(.failure(CancellationError())) }
            backend.setRunning(true)
            completion(.success(()))
        }
    }

    func stop(completion: (@Sendable () -> Void)? = nil) {
        _ = advance()
        queue.async { [backend] in
            Self.tearDown(backend)
            completion?()
        }
    }

    func capture() async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [backend] in
                guard backend.isRunning else {
                    return continuation.resume(throwing: CaptureError.notRunning)
                }
                backend.capturePhoto { continuation.resume(with: $0) }
            }
        }
    }

    private static func tearDown(_ backend: CaptureSessionBackend) {
        backend.setRunning(false)
        try? backend.setInput(deviceID: nil)
    }

    private func advance() -> Int {
        lock.withLock {
            generation += 1
            return generation
        }
    }

    private func isCurrent(_ value: Int) -> Bool { lock.withLock { generation == value } }
}

/// What `AVCapturePhotoCaptureDelegate` reports across its two callbacks.
struct PhotoCaptureOutcome {
    private var data: Data?
    private var error: Error?

    mutating func processed(data: Data?, error: Error?) {
        self.data = data
        self.error = error
    }

    func terminal(error terminalError: Error?) -> Result<Data, Error> {
        if let data { return .success(data) }
        return .failure(error ?? terminalError ?? CaptureError.noPhotoData)
    }
}

/// Delivers a result to its handler the first time only.
final class OnceCompletion<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var handler: ((Result<Value, Error>) -> Void)?

    init(_ handler: @escaping (Result<Value, Error>) -> Void) { self.handler = handler }

    func finish(_ result: Result<Value, Error>) {
        let handler = lock.withLock {
            defer { self.handler = nil }
            return self.handler
        }
        handler?(result)
    }
}

enum CaptureError: Error, LocalizedError, Equatable {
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
