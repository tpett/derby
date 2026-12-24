import DerbyCore
import SwiftUI

enum RosterLayout {
    static let minControlHeight = TargetControl.minHeight
    static let fieldHeight: CGFloat = 48
}

struct RosterButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, destructive, onDark }

    var kind: Kind = .secondary
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let tint = Theme.color(kind == .destructive ? .red : kind == .onDark ? .cream : .navy)
        configuration.label
            .font(Theme.font(size: 16, weight: .bold))
            .padding(.horizontal, 20)
            .frame(minHeight: RosterLayout.minControlHeight)
            .foregroundStyle(kind == .primary ? Theme.color(.navyDeep) : tint)
            .background(
                kind == .primary ? Theme.color(.orange) : Color.clear,
                in: RoundedRectangle(cornerRadius: 12)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(kind == .primary ? Color.clear : tint, lineWidth: 2)
            )
            .opacity(configuration.isPressed ? 0.8 : isEnabled ? 1 : 0.5)
            .contentShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct RosterCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) { content }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.color(.card), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.color(.cardLine)))
    }
}

struct RosterFieldLabel<Content: View>: View {
    let label: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(Theme.font(size: 14, weight: .semibold))
                .foregroundStyle(Theme.color(.inkMuted))
            content
        }
    }
}

extension View {
    func rosterField(invalid: Bool = false) -> some View {
        textFieldStyle(.plain)
            .padding(.horizontal, 12)
            .frame(minHeight: RosterLayout.fieldHeight)
            .targetTextFieldArea()
            .background(Theme.color(.inputWhite), in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Theme.color(invalid ? .red : .fieldLine), lineWidth: 2))
    }
}

struct StatusChipView: View {
    let chip: StatusChip

    var body: some View {
        let (background, foreground) = Self.colors(chip)
        Text(chip.label)
            .font(Theme.font(size: 14, weight: .semibold))
            .foregroundStyle(Theme.color(foreground))
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Theme.color(background), in: Capsule())
    }

    private static func colors(_ chip: StatusChip) -> (ThemeToken, ThemeToken) {
        switch chip {
        case .ready: (.chipGoodBackground, .chipGoodText)
        case .needsWeighIn, .needsInspection: (.chipAttentionBackground, .chipAttentionText)
        case .overLimit, .failedInspection, .removed: (.chipFailedBackground, .chipFailedText)
        case .notHere, .withdrawn: (.chipNeutralBackground, .chipNeutralText)
        }
    }
}
