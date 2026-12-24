import Foundation

public enum CaptureVariant: Sendable {
    case native
    case crop4x3
}

public enum CaptureFileName {
    public static func make(date: Date, sequence: Int, variant: CaptureVariant, fileExtension: String) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let stamp = String(
            format: "%04d%02d%02dT%02d%02d%02dZ", c.year!, c.month!, c.day!, c.hour!, c.minute!, c.second!)
        let suffix = variant == .crop4x3 ? "-4x3" : ""
        let ext = fileExtension.hasPrefix(".") ? String(fileExtension.dropFirst()) : fileExtension
        return "capture-\(stamp)-\(String(format: "%03d", sequence))\(suffix).\(ext)"
    }
}
