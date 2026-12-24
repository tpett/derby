import SwiftUI

struct ChampionCard: View {
    @Bindable var model: ChampionModel

    var body: some View {
        RosterCard {
            Text("CHAMPION RACE").font(CondensedFont.font(size: 28, weight: 800))
                .accessibilityAddTraits(.isHeader)
            if let banner = model.finalistBanner { ChampionBannerView(banner: banner) }
            HStack {
                Text("Finalists").foregroundStyle(Theme.color(.inkMuted))
                Spacer()
                Text(model.finalistText).font(Theme.font(size: 20, weight: .bold))
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Finalists: \(model.finalistText)")
            if model.hasFinalists {
                HStack {
                    Text("Heats").foregroundStyle(Theme.color(.inkMuted))
                    Spacer()
                    Text(model.heatText).font(Theme.font(size: 20, weight: .bold))
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Champion heats: \(model.heatText)")
            }
            if let warning = model.smallFinalWarning {
                Text(warning)
                    .font(Theme.font(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.color(.chipAttentionText))
            }
            Button(model.buildLabel) { model.requestBuild() }
                .buttonStyle(RosterButtonStyle(kind: .primary))
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(model.buildBlocker != nil)
                .help(
                    model.buildBlocker
                        ?? "Race the top finalists of each level (Shift-Command-C). Unsettled levels ask first."
                )
            if let blocker = model.buildBlocker {
                Text(blocker)
                    .font(Theme.font(size: 14))
                    .foregroundStyle(Theme.color(.inkMuted))
            }
            if let message = model.message {
                Text(message.text)
                    .font(Theme.font(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.color(message.isError ? .red : .chipGoodText))
                    .accessibilityLabel(message.isError ? "Error: \(message.text)" : message.text)
            }
        }
        .sheet(
            item: Binding(
                get: { model.confirmation.map(ChampionSheetItem.init) },
                set: { if $0 == nil { model.cancel() } })
        ) { item in
            ChampionConfirmationSheet(
                confirmation: item.confirmation, confirm: model.confirm, cancel: model.cancel)
        }
    }
}

private struct ChampionSheetItem: Identifiable {
    let confirmation: ChampionConfirmation
    var id: String { confirmation.title }
}

private struct ChampionBannerView: View {
    let banner: ChampionFinalistBanner

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(banner.headline).font(Theme.font(size: 15, weight: .bold))
            ForEach(banner.details, id: \.self) { Text($0).font(Theme.font(size: 14)) }
        }
        .foregroundStyle(Theme.color(.chipAttentionText))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Warning: \(([banner.headline] + banner.details).joined(separator: " "))")
    }
}

struct ChampionConfirmationSheet: View {
    let confirmation: ChampionConfirmation
    let confirm: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(confirmation.title)
                .font(CondensedFont.font(size: 32, weight: 800))
                .accessibilityAddTraits(.isHeader)
            if !confirmation.unsettled.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Still outstanding").font(Theme.font(size: 16, weight: .bold))
                    ForEach(confirmation.unsettled, id: \.levelName) { line in
                        Text("\(line.levelName): \(line.reasons.joined(separator: "; "))")
                            .font(Theme.font(size: 15))
                    }
                }
                .accessibilityElement(children: .combine)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(
                    "\(confirmation.finalistCount.count("finalist")) in \(confirmation.heatCount.count("heat"))"
                ).font(Theme.font(size: 16, weight: .bold))
                ForEach(confirmation.levels, id: \.levelName) {
                    Text($0.text).font(Theme.font(size: 15))
                }
            }
            .accessibilityElement(children: .combine)
            if let warning = confirmation.smallFinalWarning { warningText(warning) }
            if let warning = confirmation.rebuildWarning { warningText(warning) }
            HStack {
                Spacer()
                Button("Cancel", action: cancel)
                    .buttonStyle(RosterButtonStyle())
                    .keyboardShortcut(.cancelAction)
                    .help("Leave the champion race as it is (Escape)")
                Button(confirmation.confirmLabel, action: confirm)
                    .buttonStyle(RosterButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .help("Build the champion race with these finalists (Return)")
            }
        }
        .padding(28)
        .frame(width: 520)
        .background(Theme.color(.paper))
        .foregroundStyle(Theme.color(.ink))
    }

    private func warningText(_ text: String) -> some View {
        Text(text)
            .font(Theme.font(size: 15, weight: .semibold))
            .foregroundStyle(Theme.color(.chipAttentionText))
            .accessibilityLabel("Warning: \(text)")
    }
}
