import AVFoundation
import CameraHarnessCore

enum CameraDevices {
    static let deviceTypes: [AVCaptureDevice.DeviceType] = [
        .builtInWideAngleCamera, .external, .continuityCamera,
    ]

    static func discovery() -> AVCaptureDevice.DiscoverySession {
        AVCaptureDevice.DiscoverySession(deviceTypes: deviceTypes, mediaType: .video, position: .unspecified)
    }

    static func kind(of device: AVCaptureDevice) -> CameraKind {
        switch device.deviceType {
        case .external: .external
        case .continuityCamera: .continuity
        default: .builtIn
        }
    }

    static func info(of device: AVCaptureDevice) -> CameraInfo {
        CameraInfo(
            id: device.uniqueID, name: device.localizedName, kind: kind(of: device), isSuspended: device.isSuspended)
    }

    static func describe(_ device: AVCaptureDevice) -> [String] {
        let format = device.activeFormat
        let dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
        let fps = format.videoSupportedFrameRateRanges.map { "\($0.minFrameRate)-\($0.maxFrameRate)" }
        var lines = [
            "device \(device.localizedName) id=\(device.uniqueID) type=\(device.deviceType.rawValue) model=\(device.modelID)",
            "device manufacturer=\(device.manufacturer) suspended=\(device.isSuspended) connected=\(device.isConnected)",
            "device activeFormat \(dims.width)x\(dims.height) fps=\(fps)",
            "device focus: auto=\(device.isFocusModeSupported(.autoFocus)) continuous=\(device.isFocusModeSupported(.continuousAutoFocus)) locked=\(device.isFocusModeSupported(.locked)) pointOfInterest=\(device.isFocusPointOfInterestSupported) current=\(device.focusMode.rawValue)",
            "device exposure: continuous=\(device.isExposureModeSupported(.continuousAutoExposure)) locked=\(device.isExposureModeSupported(.locked)) pointOfInterest=\(device.isExposurePointOfInterestSupported) current=\(device.exposureMode.rawValue)",
        ]
        let native = format.supportedMaxPhotoDimensions.map { "\($0.width)x\($0.height)" }
        lines.append("device supportedMaxPhotoDimensions=\(native)")
        return lines
    }
}
