import Foundation

struct TextFit: Equatable {
    var size: Int
    var truncates: Bool
}

struct LogoSize: Equatable {
    var width: Int
    var height: Int
}

enum LogoPlacement {
    case header, welcome, sidebar

    var boxHeight: Int {
        switch self {
        case .header: 72
        case .welcome: 88
        case .sidebar: 44
        }
    }

    var boxWidth: Int {
        switch self {
        case .header, .welcome: boxHeight * 3
        case .sidebar: boxHeight
        }
    }

    func fit(imageWidth: Int, imageHeight: Int) -> LogoSize? {
        guard imageWidth > 0, imageHeight > 0 else { return nil }
        if IntMath.compare(imageWidth, boxHeight, imageHeight, boxWidth) == .orderedDescending {
            return LogoSize(width: boxWidth, height: max(1, IntMath.mulDiv(imageHeight, boxWidth, imageWidth)))
        }
        return LogoSize(width: max(1, IntMath.mulDiv(imageWidth, boxHeight, imageHeight)), height: boxHeight)
    }
}

enum NameSize {
    static let nowRacing = 84
    static let nowRacingStrip = 56
    static let heatResult = 84
    static let podium = 84
    static let podiumWinner = 108
    static let designAwards = 84
    static let upNext = 64
    static let standings = 56
    static let welcome = 64

    static let all = [
        nowRacing, nowRacingStrip, heatResult, podium, podiumWinner, designAwards, upNext, standings, welcome,
    ]
}

enum PublicFit {
    static let minimumNameSize = 56
    static let minimumLabelSize = 24

    static func name(baseSize: Int, naturalWidth: Int, boxWidth: Int) -> TextFit {
        precondition(baseSize >= minimumNameSize, "Racer name base size must be at least 56 px")
        let floor = max(minimumNameSize, IntMath.ceilMulDiv(baseSize, 70, 100))
        return fit(baseSize: baseSize, floor: floor, naturalWidth: naturalWidth, boxWidth: boxWidth)
    }

    static func headerTitle(baseSize: Int, naturalWidth: Int, boxWidth: Int) -> TextFit {
        fit(
            baseSize: baseSize, floor: IntMath.ceilMulDiv(baseSize, 1, 2), naturalWidth: naturalWidth,
            boxWidth: boxWidth)
    }

    static func label(requestedSize: Int) -> Int {
        max(minimumLabelSize, requestedSize)
    }

    static func headerTroopLine(_ troopLine: String) -> String? {
        decorated(troopLine, suffix: " · Race Day")
    }

    static func welcomeTroopLine(_ troopLine: String) -> String? {
        decorated(troopLine, suffix: " presents")
    }

    static func showsPhotoTile(photosEnabled: Bool, hasPhoto: Bool) -> Bool {
        photosEnabled && hasPhoto
    }

    private static func decorated(_ text: String, suffix: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed + suffix
    }

    private static func fit(baseSize: Int, floor: Int, naturalWidth: Int, boxWidth: Int) -> TextFit {
        guard naturalWidth > boxWidth else { return TextFit(size: baseSize, truncates: false) }
        let scaled = boxWidth <= 0 ? 0 : IntMath.mulDiv(baseSize, boxWidth, naturalWidth)
        let size = max(floor, scaled)
        let overflows = IntMath.compare(naturalWidth, size, boxWidth, baseSize) == .orderedDescending
        return TextFit(size: size, truncates: overflows)
    }
}

enum IntMath {
    /// floor(a * b / c) for non-negative operands whose quotient fits in Int.
    static func mulDiv(_ a: Int, _ b: Int, _ c: Int) -> Int {
        let product = a.multipliedFullWidth(by: b)
        return c.dividingFullWidth((product.high, product.low)).quotient
    }

    static func ceilMulDiv(_ a: Int, _ b: Int, _ c: Int) -> Int {
        let product = a.multipliedFullWidth(by: b)
        let division = c.dividingFullWidth((product.high, product.low))
        return division.remainder == 0 ? division.quotient : division.quotient + 1
    }

    /// Orders a * b against c * d without overflow, for non-negative operands.
    static func compare(_ a: Int, _ b: Int, _ c: Int, _ d: Int) -> ComparisonResult {
        let left = a.multipliedFullWidth(by: b)
        let right = c.multipliedFullWidth(by: d)
        if left.high != right.high { return left.high < right.high ? .orderedAscending : .orderedDescending }
        if left.low == right.low { return .orderedSame }
        return left.low < right.low ? .orderedAscending : .orderedDescending
    }
}
