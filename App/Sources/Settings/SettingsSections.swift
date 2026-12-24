import AppKit
import DerbyCore
import DerbyEngine
import SwiftUI
import UniformTypeIdentifiers

struct BrandingSection: View {
    let model: SettingsModel

    var body: some View {
        @Bindable var model = model
        SettingsCard(title: "Branding") {
            SettingsTextField(
                label: "Main title", text: $model.title, field: .title, model: model,
                help: "Shown on the public screen, sidebar and printouts. 1 to 40 characters.")
            SettingsTextField(
                label: "Troop line", text: $model.troopLine, field: .troopLine, model: model,
                help: "Shown under the title. Leave empty to hide it.")
            logoControls
            BrandingPreviewView(preview: model.preview)
        }
    }

    private var logoControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Logo")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.color(.inkMuted))
            HStack {
                Button("Choose logo file…", action: chooseLogo)
                    .keyboardShortcut("l", modifiers: [.command, .option])
                    .disabled(model.isChangingLogo)
                    .help(
                        model.isChangingLogo
                            ? "Saving the logo" : "Choose a PNG logo (Option-Command-L)")
                Button("Remove") { model.removeLogo() }
                    .disabled(model.engine.snapshot.event.logoURL == nil)
                    .help(
                        model.engine.snapshot.event.logoURL == nil
                            ? "There is no logo to remove" : "Remove the logo")
            }
            SettingsNote(
                text:
                    "PNG, up to 10 MB and 4096×4096 pixels. It sits on dark blue, so use the white or outlined version. The app never recolors or crops it."
            )
            FieldError(message: model.errors[.logo])
            if let note = model.logoNote { SettingsNote(text: note) }
        }
    }

    private func chooseLogo() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await model.chooseLogo(url) }
    }
}

private struct BrandingPreviewView: View {
    let preview: BrandingPreview

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Preview")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.color(.inkMuted))
            HStack(spacing: 14) {
                if let url = preview.logoURL, let image = NSImage(contentsOf: url) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 168, maxHeight: 56)
                        .accessibilityLabel("Logo")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(preview.title)
                        .font(.custom(Theme.fontFamily, size: 40).weight(.heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    if let troop = preview.troopLine {
                        Text(troop)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.color(.tan))
                    }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.color(.cream))
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.color(.navy))
            .overlay(alignment: .bottom) { Theme.color(.orange).frame(height: 3) }
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }
}

struct WelcomeTimesSection: View {
    let model: SettingsModel

    var body: some View {
        @Bindable var model = model
        SettingsCard(title: "Welcome screen times") {
            HStack(alignment: .top, spacing: 14) {
                SettingsTextField(
                    label: "Check-in", text: $model.welcomeCheckin, field: .welcomeCheckin,
                    model: model, help: "Plain text, such as 8:30 am or after lunch")
                SettingsTextField(
                    label: "Racing", text: $model.welcomeRacing, field: .welcomeRacing,
                    model: model, help: "Plain text, such as 10:00 am or after lunch")
                SettingsTextField(
                    label: "Awards", text: $model.welcomeAwards, field: .welcomeAwards,
                    model: model, help: "Plain text, such as 3:00 pm or after lunch")
            }
        }
    }
}

struct RaceRulesSection: View {
    let model: SettingsModel

    var body: some View {
        @Bindable var model = model
        SettingsCard(title: "Race rules") {
            VStack(alignment: .leading, spacing: 6) {
                Text("Heat grouping")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.color(.inkMuted))
                Picker(
                    "Heat grouping",
                    selection: Binding(
                        get: { model.settings.grouping },
                        set: { value in model.edit(.grouping) { $0.grouping = value } })
                ) {
                    Text("Mix levels, rank by level").tag(Grouping.mixed)
                    Text("Each level races separately").tag(Grouping.separate)
                }
                .labelsHidden()
                .disabled(model.groupingLockedReason != nil)
                .help(model.groupingLockedReason ?? "How heats are grouped")
                FieldError(message: model.errors[.setting(.grouping)])
            }
            HStack(alignment: .top, spacing: 14) {
                SettingsTextField(
                    label: "Weight limit (oz)", text: $model.weightLimit,
                    field: .setting(.weightLimit), model: model,
                    help: "Heaviest allowed car, in ounces, such as 5.00")
                SettingsTextField(
                    label: "Awards per level", text: $model.awardsPerLevel,
                    field: .setting(.awardsPerLevel), model: model,
                    help: "How many places get awards, 1 to 3")
            }
            flag("Drop each car's slowest run", .dropSlowest, model.settings.dropSlowest) {
                $0.dropSlowest = $1
            }
            flag("Allow an Open class", .openClassEnabled, model.settings.openClassEnabled) {
                $0.openClassEnabled = $1
            }
            flag("Merge body types in design awards", .mergeBodyTypes, model.settings.mergeBodyTypes) {
                $0.mergeBodyTypes = $1
            }
            flag("Merge levels in design awards", .mergeLevels, model.settings.mergeLevels) {
                $0.mergeLevels = $1
            }
            flag("Run a champion race", .championEnabled, model.settings.championEnabled) {
                $0.championEnabled = $1
            }
            if model.settings.championEnabled {
                SettingsTextField(
                    label: "Finalists per level", text: $model.finalistsPerLevel,
                    field: .setting(.finalistsPerLevel), model: model,
                    help: "How many cars from each level race in the final, 1 to 3")
            }
            SettingsNote(
                text:
                    "Weight limit, scoring and awards default to the 2026–2027 National Worthy Derby Standards. Changing grouping rebuilds only heats that have not run."
            )
        }
    }

    private func flag(
        _ label: String, _ field: SettingsField, _ value: Bool,
        _ apply: @escaping @Sendable (inout DerbyCore.Settings, Bool) -> Void
    ) -> some View {
        SettingsToggle(
            label: label, isOn: value, model: model, field: .setting(field),
            set: { new in model.edit(field) { apply(&$0, new) } })
    }
}

struct LevelsSection: View {
    let model: SettingsModel

    var body: some View {
        SettingsCard(title: "Program levels") {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading) {
                ForEach(model.levels.filter { $0.id != nil }, id: \.id) { level in
                    if let id = level.id {
                        SettingsToggle(
                            label: level.name, isOn: level.enabled, model: model,
                            field: .level(id),
                            set: { model.setLevel(id, enabled: $0) })
                    }
                }
            }
            SettingsNote(text: "A level with cars cannot be turned off.")
        }
    }
}

struct RaceControlSection: View {
    let model: SettingsModel

    var body: some View {
        SettingsCard(title: "Race Control") {
            SettingsToggle(
                label: "Stage and arm in one step", isOn: model.settings.stageAndArm,
                model: model, field: .setting(.stageAndArm),
                set: { value in model.edit(.stageAndArm) { $0.stageAndArm = value } })
        }
    }
}

struct ProjectorSection: View {
    let model: SettingsModel

    var body: some View {
        @Bindable var model = model
        SettingsCard(title: "Projector") {
            SettingsTextField(
                label: "Public standings: show only the top N (blank shows everyone)",
                text: $model.standingsTopN, field: .setting(.standingsTopN), model: model,
                help: "Leave empty to show every car on the public standings")
        }
    }
}

struct BackupsSection: View {
    let model: SettingsModel

    var body: some View {
        @Bindable var model = model
        SettingsCard(title: "Backups") {
            SettingsTextField(
                label: "Destination folder", text: $model.backupFolder,
                field: .setting(.backupFolder), model: model,
                help: "A full folder path, for example on an external volume")
            Button("Choose folder…", action: chooseFolder)
                .keyboardShortcut("b", modifiers: [.command, .option])
                .help("Choose the backup folder (Option-Command-B)")
            ForEach(model.backupWarnings, id: \.self) { warning in
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.color(.chipAttentionText))
            }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.backupFolder = url.path
        model.commit(.setting(.backupFolder))
    }
}
