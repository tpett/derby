@preconcurrency import AVFoundation
import CameraHarnessCore
import Foundation
import ImageIO
import UniformTypeIdentifiers

@MainActor
final class CaptureController: NSObject, AVCapturePhotoCaptureDelegate {
    let session = AVCaptureSession()
    private let photoOutput = AVCapturePhotoOutput()
    private let log: HarnessLog
    private let outputDirectory: URL
    private var sequence = 0
    private var input: AVCaptureDeviceInput?
    private var observers: [NSObjectProtocol] = []
    private var kvo: [NSKeyValueObservation] = []
    private(set) var device: AVCaptureDevice?
    var onChange: (() -> Void)?

    init(log: HarnessLog, outputDirectory: URL) {
        self.log = log
        self.outputDirectory = outputDirectory
        super.init()
        session.sessionPreset = .photo
        if session.canAddOutput(photoOutput) { session.addOutput(photoOutput) }
        observeSession()
    }

    private func observeSession() {
        let center = NotificationCenter.default
        let names: [(Notification.Name, String)] = [
            (AVCaptureSession.didStartRunningNotification, "session didStartRunning"),
            (AVCaptureSession.didStopRunningNotification, "session didStopRunning"),
            (AVCaptureSession.wasInterruptedNotification, "session wasInterrupted"),
            (AVCaptureSession.interruptionEndedNotification, "session interruptionEnded"),
            (AVCaptureSession.runtimeErrorNotification, "session runtimeError"),
        ]
        for (name, label) in names {
            observers.append(
                center.addObserver(forName: name, object: session, queue: .main) { [weak self] note in
                    let detail = note.userInfo.map { " userInfo=\($0)" } ?? ""
                    MainActor.assumeIsolated {
                        self?.log.write("evt \(label)\(detail) isRunning=\(self?.session.isRunning ?? false)")
                        self?.onChange?()
                    }
                })
        }
    }

    func select(_ newDevice: AVCaptureDevice?) {
        stopObservingDevice()
        session.beginConfiguration()
        if let input { session.removeInput(input) }
        input = nil
        device = nil
        if let newDevice {
            do {
                let newInput = try AVCaptureDeviceInput(device: newDevice)
                if session.canAddInput(newInput) {
                    session.addInput(newInput)
                    input = newInput
                    device = newDevice
                } else {
                    log.write("evt canAddInput=false for \(newDevice.localizedName)")
                }
            } catch {
                log.write("evt AVCaptureDeviceInput failed: \(error)")
            }
        }
        session.commitConfiguration()
        if let device {
            CameraDevices.describe(device).forEach { log.write("evt \($0)") }
            log.write("evt photoOutput codecs=\(photoOutput.availablePhotoCodecTypes.map(\.rawValue))")
            observeDevice(device)
            startSession()
        } else {
            stopSession()
        }
        onChange?()
    }

    private func observeDevice(_ device: AVCaptureDevice) {
        kvo.append(
            device.observe(\.isSuspended, options: [.new]) { [weak self] d, _ in
                Task { @MainActor in self?.log.write("evt device \(d.localizedName) isSuspended=\(d.isSuspended)") }
            })
        kvo.append(
            device.observe(\.isConnected, options: [.new]) { [weak self] d, _ in
                Task { @MainActor in self?.log.write("evt device \(d.localizedName) isConnected=\(d.isConnected)") }
            })
    }

    private func stopObservingDevice() {
        kvo.removeAll()
    }

    func startSession() {
        guard !session.isRunning else { return }
        let session = session
        DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
    }

    func stopSession() {
        guard session.isRunning else { return }
        let session = session
        DispatchQueue.global(qos: .userInitiated).async { session.stopRunning() }
    }

    func setLocked(_ locked: Bool) {
        guard let device else { return }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            let focus: AVCaptureDevice.FocusMode = locked ? .locked : .continuousAutoFocus
            if device.isFocusModeSupported(focus) { device.focusMode = focus }
            let exposure: AVCaptureDevice.ExposureMode = locked ? .locked : .continuousAutoExposure
            if device.isExposureModeSupported(exposure) { device.exposureMode = exposure }
            log.write(
                "evt focus=\(device.focusMode.rawValue) exposure=\(device.exposureMode.rawValue) requestedLock=\(locked)"
            )
        } catch {
            log.write("evt lockForConfiguration failed: \(error)")
        }
    }

    func capture() {
        guard device != nil, session.isRunning else {
            log.write("evt capture refused: no running session")
            return
        }
        let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
        if let largest = device?.activeFormat.supportedMaxPhotoDimensions.max(by: { $0.width < $1.width }) {
            settings.maxPhotoDimensions = largest
        }
        log.write(
            "evt capture requested maxPhotoDimensions=\(settings.maxPhotoDimensions.width)x\(settings.maxPhotoDimensions.height)"
        )
        photoOutput.capturePhoto(with: settings, delegate: self)
    }

    nonisolated func photoOutput(
        _ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?
    ) {
        let data = photo.fileDataRepresentation()
        Task { @MainActor in self.save(data, error: error) }
    }

    private func save(_ data: Data?, error: Error?) {
        if let error {
            log.write("evt capture failed: \(error)")
            return
        }
        guard let data else {
            log.write("evt capture produced no data")
            return
        }
        sequence += 1
        let now = Date()
        let name = CaptureFileName.make(date: now, sequence: sequence, variant: .native, fileExtension: "jpg")
        let url = outputDirectory.appendingPathComponent(name)
        do {
            try data.write(to: url)
        } catch {
            log.write("evt write failed: \(error)")
            return
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            log.write("evt saved \(name) \(data.count)B (unreadable by ImageIO)")
            return
        }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        let w = props[kCGImagePropertyPixelWidth] as? Int ?? 0
        let h = props[kCGImagePropertyPixelHeight] as? Int ?? 0
        let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
        let type = CGImageSourceGetType(source).map { $0 as String } ?? "unknown"
        log.write("evt saved \(name) \(data.count)B type=\(type) pixels=\(w)x\(h) exifOrientation=\(orientation)")

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(w, h),
        ]
        guard let upright = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            log.write("evt could not decode upright image for 4:3 crop")
            return
        }
        let rect = Crop.centered4x3(in: PixelSize(width: upright.width, height: upright.height))
        let cgRect = CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
        guard let cropped = upright.cropping(to: cgRect) else {
            log.write("evt crop failed rect=\(rect)")
            return
        }
        let croppedName = CaptureFileName.make(date: now, sequence: sequence, variant: .crop4x3, fileExtension: "jpg")
        let croppedURL = outputDirectory.appendingPathComponent(croppedName)
        guard
            let destination = CGImageDestinationCreateWithURL(
                croppedURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { return }
        CGImageDestinationAddImage(
            destination, cropped, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            log.write("evt crop write failed")
            return
        }
        let bytes = (try? FileManager.default.attributesOfItem(atPath: croppedURL.path)[.size] as? Int) ?? 0
        log.write(
            "evt saved \(croppedName) \(bytes)B pixels=\(cropped.width)x\(cropped.height) cropOf=\(upright.width)x\(upright.height) rect=\(rect)"
        )
    }
}
