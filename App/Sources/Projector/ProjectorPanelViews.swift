import DerbyEngine
import SwiftUI

struct ProjectorPanelCard: View {
    let model: ProjectorPanelModel

    var body: some View {
        RosterCard {
            Text("PROJECTOR SCREEN").font(CondensedFont.font(size: 28, weight: 700))
            VStack(spacing: 8) {
                let buttons = model.buttons
                ForEach(Array(stride(from: 0, to: buttons.count, by: 2)), id: \.self) { start in
                    HStack(spacing: 8) {
                        ForEach(buttons[start..<min(start + 2, buttons.count)]) { button in
                            SceneButtonView(model: model, button: button)
                        }
                    }
                }
            }
            ProjectorAutoShowToggle(model: model)
            ProjectorErrorLine(model: model)
            ProjectorWindowControls(model: model)
        }
    }
}

struct ProjectorDisplayCard: View {
    let model: ProjectorPanelModel

    var body: some View {
        RosterCard {
            Text("PROJECTOR DISPLAY").font(CondensedFont.font(size: 28, weight: 700))
            if let warning = model.warning { ProjectorWarningCard(warning: warning, action: model.warningAction) }
            ProjectorWindowControls(model: model)
            ProjectorAutoShowToggle(model: model)
            ProjectorSequenceSettings(model: model)
            ProjectorErrorLine(model: model)
        }
    }
}

struct ProjectorAutoShowToggle: View {
    let model: ProjectorPanelModel

    var body: some View {
        TargetToggle(
            "Auto-show result after accepting",
            isOn: Binding(get: { model.autoShowResult }, set: { model.setAutoShowResult($0) })
        )
        .help("Show the heat result, then standings, each time a heat is accepted")
    }
}

struct ProjectorErrorLine: View {
    let model: ProjectorPanelModel

    var body: some View {
        if let error = model.error {
            Text(error)
                .font(Theme.font(size: 14, weight: .semibold))
                .foregroundStyle(Theme.color(.chipFailedText))
                .accessibilityLabel("Error: \(error)")
        }
    }
}

struct ProjectorSequenceSettings: View {
    let model: ProjectorPanelModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                ProjectorSecondsField(model: model, field: .resultSeconds, label: "Result screen (seconds)")
                ProjectorSecondsField(model: model, field: .standingsSeconds, label: "Standings screen (seconds)")
            }
            TargetToggle(
                "Show car photos",
                isOn: Binding(get: { model.showPhotos }, set: { model.setShowPhotos($0) })
            )
            .help("Show car photos on the public screen")
        }
    }
}

private struct ProjectorSecondsField: View {
    let model: ProjectorPanelModel
    let field: SettingsField
    let label: String

    var body: some View {
        let problem = model.message(for: field)
        RosterFieldLabel(label: label) {
            TextField(
                "", text: Binding(get: { model.secondsText(field) }, set: { model.setSeconds(field, $0) })
            )
            .font(Theme.font(size: 16))
            .rosterField(invalid: problem != nil)
            .accessibilityLabel(label)
            if let problem {
                Text(problem)
                    .font(Theme.font(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.color(.red))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct ProjectorWindowControls: View {
    let model: ProjectorPanelModel

    var body: some View {
        if model.hasWindowControls {
            let status = model.windowStatus
            VStack(alignment: .leading, spacing: 12) {
                Text(status.text)
                    .font(Theme.font(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.color(Self.color(status.tone)))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(status.text)
                RosterFieldLabel(label: "Show public screen on") {
                    TargetMenu {
                        ForEach(model.displayChoices) { choice in
                            Button {
                                model.chooseDisplay(choice.uuid)
                            } label: {
                                if choice.isChosen {
                                    Label(choice.title, systemImage: "checkmark")
                                } else {
                                    Text(choice.title)
                                }
                            }
                        }
                    } label: {
                        Text(model.displayTitle).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .disabled(model.displayChoices.isEmpty)
                    .accessibilityLabel("Show public screen on")
                    .accessibilityValue(model.displayTitle)
                    .help(
                        model.displayChoices.isEmpty
                            ? "No displays were found" : "Choose the display the public screen opens on")
                }
                HStack(spacing: 12) {
                    Button(model.windowToggleTitle) { model.toggleWindow() }
                        .buttonStyle(RosterButtonStyle(kind: .primary))
                        .help("\(model.windowToggleTitle) (Option-Command-P)")
                    Button(model.testPatternTitle) { model.toggleTestPattern() }
                        .buttonStyle(RosterButtonStyle())
                        .disabled(model.testPatternBlocker != nil)
                        .help(model.testPatternBlocker ?? "Show the screen-edge and lane-color check")
                }
            }
        }
    }

    private static func color(_ tone: ProjectorStatus.Tone) -> ThemeToken {
        switch tone {
        case .neutral: .inkMuted
        case .good: .chipGoodText
        case .warning: .chipFailedText
        }
    }
}

private struct SceneButtonView: View {
    let model: ProjectorPanelModel
    let button: ProjectorSceneButton

    var body: some View {
        let help =
            button.blocker
            ?? "Show \(button.title) (Command-\(button.kind.shortcutDigit))"
        Group {
            if button.choices.isEmpty {
                Button(button.title) { model.show(button) }
                    .buttonStyle(SceneButtonStyle(isSelected: button.isCurrent))
            } else {
                TargetMenu(isSelected: button.isCurrent) {
                    ForEach(button.choices) { choice in
                        Button {
                            model.show(choice)
                        } label: {
                            if choice.isCurrent {
                                Label(choice.title, systemImage: "checkmark")
                            } else {
                                Text(choice.title)
                            }
                        }
                    }
                } label: {
                    Text(button.title).frame(maxWidth: .infinity)
                }
            }
        }
        .disabled(button.blocker != nil)
        .help(help)
        .accessibilityLabel(button.title)
        .accessibilityAddTraits(button.isCurrent ? .isSelected : [])
    }
}

private struct SceneButtonStyle: ButtonStyle {
    var isSelected: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.font(size: 15, weight: .semibold))
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: TargetControl.minHeight)
            .foregroundStyle(Theme.color(isSelected ? .cream : .ink))
            .background(Theme.color(isSelected ? .navy : .inputWhite), in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10).stroke(Theme.color(isSelected ? .navy : .fieldLine), lineWidth: 2)
            )
            .opacity(configuration.isPressed ? 0.8 : isEnabled ? 1 : 0.5)
            .contentShape(RoundedRectangle(cornerRadius: 10))
    }
}
