import Foundation
import Observation

@MainActor
@Observable
final class CameraSheetModel {
    enum Phase: Equatable {
        case starting, live, capturing, denied, restricted, noCamera
        case stopped(String)
    }

    struct Problem: Equatable {
        var title: String
        var detail: String
    }

    private(set) var phase: Phase = .starting
    private(set) var cameras: [CameraInfo] = []
    private(set) var selectedID: String?
    private(set) var message: String?
    private(set) var isFinished = false
    private(set) var pendingRefresh: Task<Void, Never>?

    private let provider: CaptureProviding
    private let attach: @MainActor (URL) async -> String?
    private let temporaryDirectory: URL
    private var generation = 0
    private var isClosed = false

    /// `attach` hands the captured file to the photo pipeline and returns why it was refused, or nil.
    init(
        provider: CaptureProviding,
        temporaryDirectory: URL = FileManager.default.temporaryDirectory,
        attach: @escaping @MainActor (URL) async -> String?
    ) {
        self.provider = provider
        self.attach = attach
        self.temporaryDirectory = temporaryDirectory
        provider.onCamerasChanged = { [weak self] in self?.camerasChanged() }
        provider.onSessionEnded = { [weak self] reason in self?.sessionEnded(reason) }
    }

    var problem: Problem? {
        switch phase {
        case .starting, .live, .capturing: nil
        case .denied:
            Problem(
                title: "Camera access is off",
                detail: "Allow Derby in System Settings > Privacy & Security > Camera, then come back here.")
        case .restricted:
            Problem(
                title: "Camera access is restricted",
                detail: "A profile or parental control blocks the camera on this Mac. Choose a file instead.")
        case .noCamera:
            Problem(
                title: "No camera found",
                detail: "Plug in a USB camera or bring an iPhone near this Mac. You can also choose a file instead.")
        case .stopped(let reason):
            Problem(title: "The camera stopped", detail: reason)
        }
    }

    var captureBlocker: String? {
        switch phase {
        case .live: nil
        case .starting: "Waiting for the camera to start."
        case .capturing: "Taking the photo…"
        case .denied, .restricted, .noCamera, .stopped: problem?.title
        }
    }

    var needsSystemSettings: Bool { phase == .denied }

    func open() async { await resolveAccess(restart: true) }

    func retry() async { await resolveAccess(restart: true) }

    /// For when the app becomes active again: access may have been changed in System Settings.
    func refreshAuthorization() async { await resolveAccess(restart: false) }

    func select(_ id: String) async {
        guard phase != .capturing, !isClosed, cameras.contains(where: { $0.id == id }) else { return }
        selectedID = id
        await start(id)
    }

    func capture() async {
        guard phase == .live, !isClosed else { return }
        phase = .capturing
        message = nil
        let data: Data
        do {
            data = try await provider.capture()
        } catch {
            finishCapture(message: "The photo could not be taken: \(error.localizedDescription)")
            return
        }
        guard !isClosed else { return }
        let url = temporaryDirectory.appendingPathComponent("derby-capture-\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            try data.write(to: url)
        } catch {
            finishCapture(message: "The photo could not be saved: \(error.localizedDescription)")
            return
        }
        let refusal = await attach(url)
        guard !isClosed else { return }
        finishCapture(message: refusal)
        isFinished = refusal == nil
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        generation += 1
        provider.stop()
    }

    private func finishCapture(message: String?) {
        if phase == .capturing { phase = .live }
        self.message = message
    }

    private func resolveAccess(restart: Bool) async {
        var access = provider.authorization
        if access == .notDetermined { access = await provider.requestAccess() }
        guard !isClosed else { return }
        switch access {
        case .authorized:
            if restart || phase == .denied || phase == .restricted {
                await reload(restart: true)
            }
        case .restricted:
            halt(.restricted)
        case .denied, .notDetermined:
            halt(.denied)
        }
    }

    private func halt(_ newPhase: Phase) {
        generation += 1
        provider.stop()
        phase = newPhase
    }

    private func reload(restart: Bool) async {
        let list = CameraCatalog.pickable(provider.cameras())
        let previous = selectedID
        cameras = list
        selectedID = CameraCatalog.selection(in: list, previousID: previous)
        guard let id = selectedID else {
            halt(.noCamera)
            return
        }
        let running = phase == .live || phase == .capturing
        if !restart, id == previous, running { return }
        await start(id)
    }

    private func start(_ id: String) async {
        generation += 1
        let mine = generation
        phase = .starting
        message = nil
        do {
            try await provider.start(cameraID: id)
            guard mine == generation else { return }
            phase = .live
        } catch {
            guard mine == generation else { return }
            phase = .stopped(error.localizedDescription)
        }
    }

    private func camerasChanged() {
        guard !isClosed, phase != .denied, phase != .restricted else { return }
        pendingRefresh = Task { await reload(restart: false) }
    }

    private func sessionEnded(_ reason: String) {
        guard !isClosed, phase == .live || phase == .capturing || phase == .starting else { return }
        generation += 1
        phase = .stopped(reason)
    }
}
