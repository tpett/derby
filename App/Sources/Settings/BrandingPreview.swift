import DerbyEngine
import Foundation

struct BrandingPreview: Equatable {
    let title: String
    let troopLine: String?
    let logoURL: URL?

    init(title: String, troopLine: String?, logoURL: URL?) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.title = (trimmed.isEmpty ? RaceEngine.defaultTitle : trimmed).uppercased()
        self.troopLine = troopLine.flatMap(PublicFit.headerTroopLine)?.uppercased()
        self.logoURL = logoURL
    }

    func titleFit(baseSize: Int, boxWidth: Int) -> TextFit {
        PublicFit.headerTitle(
            baseSize: baseSize,
            naturalWidth: CondensedFont.measuredWidth(of: title, size: CGFloat(baseSize)),
            boxWidth: boxWidth)
    }

    func logoSize(imageWidth: Int, imageHeight: Int) -> LogoSize? {
        LogoPlacement.header.fit(imageWidth: imageWidth, imageHeight: imageHeight)
    }
}
