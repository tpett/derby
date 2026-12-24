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

    /// The operator reads these off the projector to confirm which display the window is on and how it is scaled.
    static func displayLines(for screen: ProjectorScreen) -> (name: String, detail: String) {
        let size = ProjectorPlanner.frame(for: screen).size
        let scale = Double(screen.scale).formatted(.number.precision(.fractionLength(0...1)))
        let pixels = CGSize(
            width: (size.width * screen.scale).rounded(), height: (size.height * screen.scale).rounded())
        let drawn = Int((PublicCanvas.fit(in: size).scale * 100).rounded())
        return (
            screen.name,
            "\(Int(size.width)) × \(Int(size.height)) points at \(scale)x = "
                + "\(Int(pixels.width)) × \(Int(pixels.height)) pixels · scenes drawn at \(drawn)%"
        )
    }

    static func laneColors(laneCount: Int) -> [ThemeToken] {
        guard laneCount > 0 else { return [] }
        return (1...laneCount).map(SceneLane.color(forLane:))
    }
}

struct TestPatternView: View {
    let laneCount: Int
    let screen: ProjectorScreen

    var body: some View {
        let safe = TestPatternLayout.safeArea
        let lines = TestPatternLayout.displayLines(for: screen)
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
                VStack(spacing: 12) {
                    Text(lines.name)
                        .font(Theme.font(size: CGFloat(TestPatternLayout.labelSize), weight: .bold))
                        .foregroundStyle(Theme.color(.cream))
                    Text(lines.detail)
                        .font(Theme.font(size: CGFloat(TestPatternLayout.labelSize), weight: .semibold))
                        .foregroundStyle(Theme.color(.tan))
                    Text("Dashed line marks the 5% margins")
                        .font(Theme.font(size: CGFloat(TestPatternLayout.labelSize), weight: .semibold))
                        .foregroundStyle(Theme.color(.tan))
                }
            }
        }
        .frame(width: PublicCanvas.size.width, height: PublicCanvas.size.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Test pattern")
    }
}
