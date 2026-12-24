import CoreGraphics
import SwiftUI

enum TestPatternLayout {
    static let marginFraction: CGFloat = 0.05
    static let borderWidth: CGFloat = 8
    static let labelSize = PublicFit.minimumLabelSize
    static let sampleNameSize = PublicFit.minimumNameSize

    static var safeArea: CGRect {
        let size = PublicCanvas.size
        let dx = size.width * marginFraction
        let dy = size.height * marginFraction
        return CGRect(x: dx, y: dy, width: size.width - 2 * dx, height: size.height - 2 * dy)
    }

    static func laneColors(laneCount: Int) -> [ThemeToken] {
        guard laneCount > 0 else { return [] }
        return (1...laneCount).map(SceneLane.color(forLane:))
    }
}

struct TestPatternView: View {
    let laneCount: Int

    var body: some View {
        let safe = TestPatternLayout.safeArea
        ZStack {
            Theme.color(.navyDeep)
            Rectangle()
                .strokeBorder(Theme.color(.cream), lineWidth: TestPatternLayout.borderWidth)
            Rectangle()
                .strokeBorder(Theme.color(.tan), style: StrokeStyle(lineWidth: 3, dash: [16, 12]))
                .frame(width: safe.width, height: safe.height)
            VStack(spacing: 40) {
                Text("TEST PATTERN")
                    .font(CondensedFont.font(size: 108))
                    .foregroundStyle(Theme.color(.orange))
                Text("Sample Racer Name")
                    .font(Theme.font(size: CGFloat(TestPatternLayout.sampleNameSize), weight: .bold))
                    .foregroundStyle(Theme.color(.cream))
                HStack(spacing: 24) {
                    ForEach(Array(TestPatternLayout.laneColors(laneCount: laneCount).enumerated()), id: \.offset) {
                        index, token in
                        Text("LANE \(index + 1)")
                            .font(Theme.font(size: CGFloat(TestPatternLayout.labelSize), weight: .bold))
                            .foregroundStyle(Theme.color(.navyDarkest))
                            .frame(width: 220, height: 96)
                            .background(Theme.color(token), in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                Text("1920 × 1080 · dashed line marks the 5% margins")
                    .font(Theme.font(size: CGFloat(TestPatternLayout.labelSize), weight: .semibold))
                    .foregroundStyle(Theme.color(.tan))
            }
        }
        .frame(width: PublicCanvas.size.width, height: PublicCanvas.size.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Test pattern")
    }
}
