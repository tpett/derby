enum CameraKind: Int, Sendable {
    case builtIn
    case external
    case continuity

    var label: String {
        switch self {
        case .builtIn: "built-in"
        case .external: "USB"
        case .continuity: "iPhone"
        }
    }
}

struct CameraInfo: Equatable, Sendable {
    let id: String
    let name: String
    let kind: CameraKind
    let isSuspended: Bool

    var pickerTitle: String { "\(name) (\(kind.label))" }
}

enum CameraCatalog {
    static func pickable(_ cameras: [CameraInfo]) -> [CameraInfo] {
        var seen = Set<String>()
        let unique = cameras.filter { !$0.isSuspended && seen.insert($0.id).inserted }
        return unique.sorted { a, b in
            if a.kind != b.kind { return a.kind.rawValue < b.kind.rawValue }
            let (an, bn) = (a.name.lowercased(), b.name.lowercased())
            if an != bn { return an < bn }
            return a.id < b.id
        }
    }

    static func selection(in cameras: [CameraInfo], previousID: String?) -> String? {
        if let previousID, cameras.contains(where: { $0.id == previousID }) { return previousID }
        return cameras.first?.id
    }
}

enum CameraAuthorization: Sendable {
    case notDetermined
    case restricted
    case denied
    case authorized

    /// Takes `AVAuthorizationStatus.rawValue`, so this file stays free of AVFoundation.
    init(statusRawValue: Int) {
        switch statusRawValue {
        case 0: self = .notDetermined
        case 1: self = .restricted
        case 3: self = .authorized
        default: self = .denied
        }
    }

    var canCapture: Bool { self == .authorized }
}
