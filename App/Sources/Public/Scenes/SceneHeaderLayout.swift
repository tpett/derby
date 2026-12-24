enum SceneHeaderLayout {
    static let height = 128
    static let horizontalPadding = 64
    static let titleSize = 60
    static let troopSize = PublicFit.label(requestedSize: 24)
    static let logoGap = 24
    static let minimumGap = 48

    static func titleBoxWidth(logo: LogoSize?, trailingWidth: Int) -> Int {
        let logoWidth = logo.map { $0.width + logoGap } ?? 0
        return max(0, 1920 - 2 * horizontalPadding - logoWidth - trailingWidth - minimumGap)
    }

    static func troopText(_ troopLine: String?) -> String? {
        troopLine.flatMap(PublicFit.headerTroopLine)
    }

    static func logoSize(pixelWidth: Int, pixelHeight: Int) -> LogoSize? {
        LogoPlacement.header.fit(imageWidth: pixelWidth, imageHeight: pixelHeight)
    }
}
