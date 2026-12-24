import CoreGraphics
import Foundation

struct ProjectorScreen: Equatable {
    var uuid: String
    var name: String
    var frame: CGRect
    var isMain: Bool
    var scale: CGFloat

    init(uuid: String, name: String, frame: CGRect, isMain: Bool, scale: CGFloat = 1) {
        self.uuid = Self.normalized(uuid)
        self.name = name
        self.frame = frame
        self.isMain = isMain
        self.scale = scale
    }

    static func normalized(_ uuid: String) -> String {
        uuid.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }
}

/// What the operator would recognise a display by when its UUID has changed.
struct ProjectorDisplayLook: Equatable {
    var name: String
    var size: CGSize

    init(name: String, size: CGSize) {
        self.name = name
        self.size = size
    }

    init(_ screen: ProjectorScreen) {
        self.init(name: screen.name, size: ProjectorPlanner.frame(for: screen).size)
    }
}

enum ProjectorWarning: Equatable {
    case noDisplay
    case displayLost
    case mirrored
    case displayIdentityChanged(ProjectorScreen)

    var title: String {
        switch self {
        case .noDisplay: "No projector display"
        case .displayLost: "Projector display disconnected"
        case .mirrored: "Displays are mirrored"
        case .displayIdentityChanged: "Projector display came back as a new device"
        }
    }

    var message: String {
        switch self {
        case .noDisplay:
            "No projector display found. Connect the projector, then choose it from the Projector menu."
        case .displayLost:
            "The projector display is disconnected. Racing continues. The public screen returns when the display does."
        case .mirrored:
            "Displays are mirrored, so the audience would see the management window. "
                + "Switch to an extended display in System Settings > Displays."
        case .displayIdentityChanged(let screen):
            "A display named \u{201C}\(screen.name)\u{201D} of the same size appeared, but macOS gave it a new identity, "
                + "so it is not assumed to be the projector. The public screen stays hidden until you confirm it."
        }
    }
}

enum ProjectorPlan: Equatable {
    case closed
    case show(screen: ProjectorScreen, frame: CGRect)
    case hidden(ProjectorWarning)
}

enum ProjectorPlanner {
    static func plan(
        isOpen: Bool, remembered: String?, rememberedLook: ProjectorDisplayLook? = nil,
        screens: [ProjectorScreen], isMirroring: Bool
    ) -> ProjectorPlan {
        guard isOpen else { return .closed }
        if isMirroring { return .hidden(.mirrored) }
        guard let remembered else {
            guard let screen = screens.first(where: { !$0.isMain }) else { return .hidden(.noDisplay) }
            return .show(screen: screen, frame: frame(for: screen))
        }
        let wanted = ProjectorScreen.normalized(remembered)
        guard let screen = screens.first(where: { $0.uuid == wanted }) else {
            guard let look = rememberedLook, let candidate = lookalike(of: look, in: screens) else {
                return .hidden(.displayLost)
            }
            return .hidden(.displayIdentityChanged(candidate))
        }
        return .show(screen: screen, frame: frame(for: screen))
    }

    /// A display that kept its name and size under a new UUID, which AirPlay displays can do on reconnect.
    private static func lookalike(of look: ProjectorDisplayLook, in screens: [ProjectorScreen]) -> ProjectorScreen? {
        let matches = screens.filter { !$0.isMain && ProjectorDisplayLook($0) == look }
        return matches.count == 1 ? matches[0] : nil
    }

    /// `NSScreen.frame`, not `visibleFrame`, so the window covers the menu bar and Dock region.
    static func frame(for screen: ProjectorScreen) -> CGRect {
        screen.frame.standardized.integral
    }

    /// The frame to move a window to, or nil when it already has it, which keeps screen-change
    /// notifications that the move itself causes from looping.
    static func repositioning(windowFrame: CGRect?, for plan: ProjectorPlan) -> CGRect? {
        guard case .show(_, let target) = plan, windowFrame != target else { return nil }
        return target
    }
}

protocol ProjectorStorage: AnyObject {
    func string(forKey key: String) -> String?
    func set(_ value: String?, forKey key: String)
}

final class UserDefaultsProjectorStorage: ProjectorStorage {
    private let defaults: UserDefaults

    init(_ defaults: UserDefaults = .standard) { self.defaults = defaults }

    func string(forKey key: String) -> String? { defaults.string(forKey: key) }

    func set(_ value: String?, forKey key: String) { defaults.set(value, forKey: key) }
}

/// The projector is remembered by display UUID, for the machine rather than the event.
struct ProjectorDisplayStore {
    static let key = "projectorDisplayUUID"

    static let nameKey = "projectorDisplayName"
    static let sizeKey = "projectorDisplaySize"

    let storage: any ProjectorStorage

    init(storage: any ProjectorStorage = UserDefaultsProjectorStorage()) {
        self.storage = storage
    }

    var remembered: String? {
        guard let raw = storage.string(forKey: Self.key) else { return nil }
        let uuid = ProjectorScreen.normalized(raw)
        return uuid.isEmpty ? nil : uuid
    }

    var rememberedLook: ProjectorDisplayLook? {
        guard remembered != nil, let name = storage.string(forKey: Self.nameKey),
            let size = storage.string(forKey: Self.sizeKey)
        else { return nil }
        let parts = size.split(separator: "x").compactMap { Double($0) }
        guard parts.count == 2 else { return nil }
        return ProjectorDisplayLook(name: name, size: CGSize(width: parts[0], height: parts[1]))
    }

    func remember(_ screen: ProjectorScreen) {
        let look = ProjectorDisplayLook(screen)
        storage.set(screen.uuid, forKey: Self.key)
        storage.set(look.name, forKey: Self.nameKey)
        storage.set("\(Int(look.size.width))x\(Int(look.size.height))", forKey: Self.sizeKey)
    }

    func forget() {
        storage.set(nil, forKey: Self.key)
        storage.set(nil, forKey: Self.nameKey)
        storage.set(nil, forKey: Self.sizeKey)
    }
}
