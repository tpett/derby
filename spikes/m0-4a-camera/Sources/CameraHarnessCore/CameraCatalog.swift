public enum CameraKind: Int, Sendable {
    case builtIn
    case external
    case continuity
}

public struct CameraInfo: Equatable, Sendable {
    public let id: String
    public let name: String
    public let kind: CameraKind
    public let isSuspended: Bool

    public init(id: String, name: String, kind: CameraKind, isSuspended: Bool) {
        self.id = id
        self.name = name
        self.kind = kind
        self.isSuspended = isSuspended
    }
}

public enum CameraCatalog {
    public static func pickable(_ cameras: [CameraInfo]) -> [CameraInfo] {
        var seen = Set<String>()
        let unique = cameras.filter { !$0.isSuspended && seen.insert($0.id).inserted }
        return unique.sorted { a, b in
            if a.kind != b.kind { return a.kind.rawValue < b.kind.rawValue }
            let (an, bn) = (a.name.lowercased(), b.name.lowercased())
            if an != bn { return an < bn }
            return a.id < b.id
        }
    }

    public static func selection(in cameras: [CameraInfo], previousID: String?) -> String? {
        if let previousID, cameras.contains(where: { $0.id == previousID }) { return previousID }
        return cameras.first?.id
    }
}

public enum CameraAuthorization: Sendable {
    case notDetermined
    case restricted
    case denied
    case authorized

    public init(statusRawValue: Int) {
        switch statusRawValue {
        case 0: self = .notDetermined
        case 1: self = .restricted
        case 3: self = .authorized
        default: self = .denied
        }
    }

    public var canCapture: Bool { self == .authorized }

    public var guidance: String {
        switch self {
        case .notDetermined: "Camera access has not been requested yet."
        case .restricted: "Camera access is restricted by a profile or parental control."
        case .denied: "Camera access is denied. Allow it in System Settings > Privacy & Security > Camera."
        case .authorized: "Camera access granted."
        }
    }
}
