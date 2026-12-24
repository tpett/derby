import SwiftUI

enum SimulatorLabel {
    static let text = "SIMULATOR"
    static func isShown(on screen: SidebarScreen, simulatorActive: Bool) -> Bool {
        simulatorActive
    }

    static let accessibilityText = "Simulator timer active. Results are not from the real track."
}

struct SimulatorBanner: View {
    var body: some View {
        Text(SimulatorLabel.text)
            .font(Theme.font(size: 14, weight: .heavy))
            .tracking(2)
            .foregroundStyle(Theme.color(.navyDeep))
            .frame(maxWidth: .infinity, minHeight: 28)
            .background(Theme.color(.orange))
            .accessibilityLabel(SimulatorLabel.accessibilityText)
            .help("The simulator is the active timer. Race Control results are not from the real track.")
    }
}
