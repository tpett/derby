import Foundation

/// A POSIX error from a serial port, classified by what the operator can do about it.
public enum SerialFailure: Equatable, Sendable {
    case busy
    case missing
    case notPermitted
    case unsupportedSettings
    case deviceGone
    case other(code: Int32)

    public init(code: Int32) {
        switch code {
        case EBUSY: self = .busy
        case ENOENT, ENOTDIR: self = .missing
        case EACCES, EPERM: self = .notPermitted
        case EINVAL, ENOTSUP, ENOTTY: self = .unsupportedSettings
        case EIO, ENXIO, ENODEV: self = .deviceGone
        default: self = .other(code: code)
        }
    }

    public var message: String {
        switch self {
        case .busy:
            "Another program is using this port. Close it, or unplug and replug the timer, then try again."
        case .missing:
            "The port is not there. Check the USB cable, then press Refresh ports."
        case .notPermitted:
            "This Mac does not let Derby open that port. Check System Settings, Privacy & Security."
        case .unsupportedSettings:
            "The port rejected the timer's serial settings. Check the baud rate and framing in the profile."
        case .deviceGone:
            "The timer stopped answering. Check the USB cable and power."
        case .other(let code): "The port could not be opened (error \(code))."
        }
    }
}
