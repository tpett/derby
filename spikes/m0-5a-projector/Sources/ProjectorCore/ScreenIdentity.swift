import CoreGraphics
import Foundation

public struct DisplayID: Hashable, Sendable {
    public let uuid: String

    public init(uuid: String) {
        self.uuid = uuid.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }
}

public struct ScreenInfo: Equatable, Sendable {
    public let id: DisplayID
    public let name: String
    public let frame: CGRect
    public let isMain: Bool

    public init(id: DisplayID, name: String, frame: CGRect, isMain: Bool) {
        self.id = id
        self.name = name
        self.frame = frame
        self.isMain = isMain
    }
}

public enum ScreenResolution: Equatable, Sendable {
    case remembered(ScreenInfo)
    case fallback(ScreenInfo, missing: DisplayID?)
    case unavailable(missing: DisplayID?)
}

/// A remembered main screen is honoured, but a fallback never lands on the main screen: that is the operator's laptop.
public func resolveScreen(remembered: DisplayID?, in screens: [ScreenInfo]) -> ScreenResolution {
    if let remembered, let match = screens.first(where: { $0.id == remembered }) {
        return .remembered(match)
    }
    if let other = screens.first(where: { !$0.isMain }) {
        return .fallback(other, missing: remembered)
    }
    return .unavailable(missing: remembered)
}

public func borderlessFrame(for screen: ScreenInfo) -> CGRect {
    screen.frame.standardized.integral
}

public func borderlessRepositioning(windowFrame: CGRect?, on screen: ScreenInfo) -> CGRect? {
    let target = borderlessFrame(for: screen)
    return windowFrame == target ? nil : target
}
