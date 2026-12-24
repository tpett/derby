import CoreGraphics
import Foundation

struct ProjectorScreen: Equatable {
    var uuid: String
    var name: String
    var frame: CGRect
    var isMain: Bool

    init(uuid: String, name: String, frame: CGRect, isMain: Bool) {
        self.uuid = Self.normalized(uuid)
        self.name = name
        self.frame = frame
        self.isMain = isMain
    }

    static func normalized(_ uuid: String) -> String {
        uuid.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }
}

enum ProjectorWarning: Equatable {
    case noDisplay
    case displayLost
    case mirrored

    var message: String {
        switch self {
        case .noDisplay:
            "No projector display found. Connect the projector, then choose it from the Projector menu."
        case .displayLost:
            "The projector display is disconnected. Racing continues. The public screen returns when the display does."
        case .mirrored:
            "Displays are mirrored, so the audience would see the management window. "
                + "Switch to an extended display in System Settings > Displays."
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
        isOpen: Bool, remembered: String?, screens: [ProjectorScreen], isMirroring: Bool
    ) -> ProjectorPlan {
        guard isOpen else { return .closed }
        if isMirroring { return .hidden(.mirrored) }
        guard let remembered else {
            guard let screen = screens.first(where: { !$0.isMain }) else { return .hidden(.noDisplay) }
            return .show(screen: screen, frame: frame(for: screen))
        }
        let wanted = ProjectorScreen.normalized(remembered)
        guard let screen = screens.first(where: { $0.uuid == wanted }) else { return .hidden(.displayLost) }
        return .show(screen: screen, frame: frame(for: screen))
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

    let storage: any ProjectorStorage

    init(storage: any ProjectorStorage = UserDefaultsProjectorStorage()) {
        self.storage = storage
    }

    var remembered: String? {
        guard let raw = storage.string(forKey: Self.key) else { return nil }
        let uuid = ProjectorScreen.normalized(raw)
        return uuid.isEmpty ? nil : uuid
    }

    func remember(_ uuid: String) { storage.set(ProjectorScreen.normalized(uuid), forKey: Self.key) }

    func forget() { storage.set(nil, forKey: Self.key) }
}
