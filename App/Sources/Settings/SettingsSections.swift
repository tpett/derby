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
                .font(Theme.font(size: 14, weight: .semibold))
                .foregroundStyle(Theme.color(.inkMuted))
            HStack {
                Button("Choose logo file…", action: chooseLogo)
                    .buttonStyle(SettingsButtonStyle())
                    .keyboardShortcut("l", modifiers: [.command, .option])
                    .disabled(model.isChangingLogo)
                    .help(
                        model.isChangingLogo
                            ? "Saving the logo" : "Choose a PNG logo (Option-Command-L)")
                Button("Remove") { model.removeLogo() }
                    .buttonStyle(SettingsButtonStyle())
                    .disabled(model.engine.snapshot.event.logoURL == nil || model.isChangingLogo)
                    .help(removeHelp)
            }
            SettingsNote(
                text:
                    "PNG, up to 10 MB and 4096×4096 pixels. It sits on dark blue, so use the white or outlined version. The app never recolors or crops it."
            )
            FieldError(message: model.errors[.logo])
            if let note = model.logoNote { SettingsNote(text: note) }
        }
    }

    private var removeHelp: String {
        if model.isChangingLogo { return "Saving the logo" }
        return model.engine.snapshot.event.logoURL == nil
            ? "There is no logo to remove" : "Remove the logo"
    }

    private func chooseLogo() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.startChoosingLogo(url)
    }
}

private struct BrandingPreviewView: View {
    let preview: BrandingPreview

    private static let padding = 20
    private static let spacing = 14

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Preview")
                .font(Theme.font(size: 14, weight: .semibold))
                .foregroundStyle(Theme.color(.inkMuted))
            GeometryReader { proxy in
                header(width: Int(proxy.size.width))
            }
            .frame(height: 72 + 32)
            .background(Theme.color(.navy))
            .overlay(alignment: .bottom) { Theme.color(.orange).frame(height: 3) }
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    private func header(width: Int) -> some View {
        let logo = loadedLogo
        let titleWidth = max(
            0, width - 2 * Self.padding - (logo.map { Int($0.size.width) + Self.spacing } ?? 0))
        let fit = preview.titleFit(baseSize: 40, boxWidth: titleWidth)
        return HStack(spacing: CGFloat(Self.spacing)) {
            if let logo {
                Image(nsImage: logo.image)
                    .resizable()
                    .frame(width: logo.size.width, height: logo.size.height)
                    .accessibilityLabel("Logo")
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(preview.title)
                    .font(CondensedFont.font(size: CGFloat(fit.size)))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let troop = preview.troopLine {
                    Text(troop)
                        .font(Theme.font(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.color(.tan))
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.color(.cream))
        .padding(.horizontal, CGFloat(Self.padding))
        .frame(maxHeight: .infinity)
    }

    private var loadedLogo: (image: NSImage, size: CGSize)? {
        guard let url = preview.logoURL, let image = NSImage(contentsOf: url),
            let rep = image.representations.first,
            let size = preview.logoSize(imageWidth: rep.pixelsWide, imageHeight: rep.pixelsHigh)
        else { return nil }
        return (image, CGSize(width: size.width, height: size.height))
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
                    .font(Theme.font(size: 14, weight: .semibold))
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
                .frame(minHeight: SettingsLayout.minControlHeight)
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
            flag(
                "Allow an Open class", .openClassEnabled, model.settings.openClassEnabled,
                disabledReason: model.openClassDisabledReason
            ) {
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
        _ label: String, _ field: SettingsField, _ value: Bool, disabledReason: String? = nil,
        _ apply: @escaping @Sendable (inout DerbyCore.Settings, Bool) -> Void
    ) -> some View {
        SettingsToggle(
            label: label, isOn: value, model: model, field: .setting(field),
            disabledReason: disabledReason,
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
                            field: .level(id), disabledReason: model.levelDisabledReason(id),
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
        @Bindable var model = model
        SettingsCard(title: "Race Control") {
            SettingsTextField(
                label: "Seconds to wait for a result after the gate opens",
                text: $model.resultTimeout, field: .resultTimeout, model: model,
                help: "After this many seconds with no result, the banner offers keep waiting, enter by hand or re-run")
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
                .buttonStyle(SettingsButtonStyle())
                .keyboardShortcut("b", modifiers: [.command, .option])
                .help("Choose the backup folder (Option-Command-B)")
            backupStatus
            ForEach(model.backupWarnings, id: \.self) { warning in
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(Theme.font(size: 14))
                    .foregroundStyle(Theme.color(.chipAttentionText))
            }
        }
    }

    private var backupStatus: some View {
        let line = model.backupLine
        let blocker = model.backUpNowBlocker
        return VStack(alignment: .leading, spacing: 10) {
            Text(line.text)
                .font(Theme.font(size: 14, weight: .semibold))
                .foregroundStyle(Theme.color(line.tone == .problem ? .chipFailedText : .inkMuted))
                .accessibilityLabel("Backups: \(line.text)")
            Button("Back up now") { model.backUpNow() }
                .buttonStyle(SettingsButtonStyle())
                .disabled(blocker != nil)
                .help(blocker ?? "Write a backup now (Shift-Command-U)")
            if let note = model.backupNote { SettingsNote(text: note) }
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
