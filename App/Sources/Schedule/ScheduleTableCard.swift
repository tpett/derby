import DerbyCore
import DerbyEngine
import SwiftUI

enum ScheduleColumns {
    static let sequence: CGFloat = 48
    static let status: CGFloat = 100
    static let actions: CGFloat = 220
    static let spacing: CGFloat = 8
    static let minLane: CGFloat = 56
}

struct ScheduleTableCard: View {
    @Bindable var model: ScheduleModel

    var body: some View {
        RosterCard {
            let sections = model.sections + (model.championSection.map { [$0] } ?? [])
            if sections.isEmpty {
                Text("No heats yet. Build the schedule once the cars are checked in.")
                    .foregroundStyle(Theme.color(.inkMuted))
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity)
            }
            ForEach(sections) { section in
                ScheduleSectionView(model: model, section: section)
            }
        }
    }
}

struct ScheduleSectionView: View {
    @Bindable var model: ScheduleModel
    let section: ScheduleSection
    @State private var deleting: ScheduleRow?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(section.title.uppercased())
                    .font(CondensedFont.font(size: 28, weight: 800))
                    .accessibilityAddTraits(.isHeader)
                if let level = section.levelID {
                    moveButton(level, .up, symbol: "arrow.up", label: "Move \(section.title) up")
                    moveButton(
                        level, .down, symbol: "arrow.down", label: "Move \(section.title) down")
                }
                Spacer()
                Text("Car numbers by lane · \(section.run) of \(section.total) heats run")
                    .font(Theme.font(size: 14))
                    .foregroundStyle(Theme.color(.inkMuted))
            }
            if !section.rows.isEmpty { headings(for: section) }
            ForEach(section.rows) { row in
                ScheduleRowView(model: model, row: row) { deleting = row }
                Divider()
            }
        }
        .alert(
            "Delete heat \(deleting?.sequence ?? 0)?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { row in
            Button("Delete", role: .destructive) { model.delete(row.id) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The heat is voided and leaves the run order. Use this for a heat made by mistake.")
        }
    }

    private func headings(for section: ScheduleSection) -> some View {
        let lanes = section.rows.map(\.cells.count).max() ?? 0
        let titles = (1...max(lanes, model.laneCount, 1)).map { "Lane \($0)" }
        return HStack(spacing: ScheduleColumns.spacing) {
            Text("Heat").frame(width: ScheduleColumns.sequence, alignment: .leading)
            ForEach(titles, id: \.self) { title in
                Text(title).frame(minWidth: ScheduleColumns.minLane, maxWidth: .infinity, alignment: .leading)
            }
            Text("Status").frame(width: ScheduleColumns.status, alignment: .trailing)
            Color.clear.frame(width: ScheduleColumns.actions, height: 1)
        }
        .font(Theme.font(size: 13, weight: .bold))
        .foregroundStyle(Theme.color(.inkMuted))
        .accessibilityHidden(true)
    }

    private func moveButton(_ level: LevelID, _ move: LevelMove, symbol: String, label: String)
        -> some View
    {
        let blocker = model.moveBlocker(level, move)
        return Button {
            model.moveLevel(level, move)
        } label: {
            Image(systemName: symbol).frame(width: 28, height: 28)
        }
        .buttonStyle(RosterButtonStyle())
        .disabled(blocker != nil)
        .help(blocker ?? label)
        .accessibilityLabel(label)
    }
}

struct ScheduleRowView: View {
    @Bindable var model: ScheduleModel
    let row: ScheduleRow
    let requestDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: ScheduleColumns.spacing) {
                Group {
                    Text("\(row.sequence)")
                        .font(CondensedFont.font(size: 28, weight: 800))
                        .frame(width: ScheduleColumns.sequence, alignment: .leading)
                    if model.editingHeat == row.id {
                        editFields
                    } else {
                        ForEach(Array(row.cells.enumerated()), id: \.offset) { lane, cell in
                            Text(cell.text)
                                .font(Theme.font(size: 20, weight: .bold))
                                .lineLimit(1)
                                .strikethrough(cell.isWithdrawn)
                                .foregroundStyle(Theme.color(cell.isWithdrawn ? .inkMuted : .ink))
                                .frame(minWidth: ScheduleColumns.minLane, maxWidth: .infinity, alignment: .leading)
                                .accessibilityLabel(
                                    "Lane \(lane + 1) \(cell.text)\(cell.isWithdrawn ? ", withdrawn" : "")"
                                )
                        }
                    }
                    status
                }
                .opacity(row.status == .voided ? 0.5 : 1)
                HStack(spacing: ScheduleColumns.spacing) { actions }
                    .frame(width: ScheduleColumns.actions, alignment: .trailing)
            }
            if model.editingHeat == row.id { editFooter }
        }
        .padding(.vertical, 6)
    }

    private var status: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(statusText)
                .font(Theme.font(size: 14, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Theme.color(.chipNeutralBackground), in: Capsule())
            if row.isOneOff {
                Text(row.counts ? "One-off, counts" : "One-off, not counted")
                    .font(Theme.font(size: 12))
                    .foregroundStyle(Theme.color(.inkMuted))
                    .multilineTextAlignment(.trailing)
            }
        }
        .frame(width: ScheduleColumns.status, alignment: .trailing)
    }

    private var statusText: String {
        switch row.status {
        case .queued: "Queued"
        case .staged: "Staged"
        case .armed: "Armed"
        case .running: "Running"
        case .done: "Done"
        case .voided: "Voided"
        }
    }

    @ViewBuilder private var actions: some View {
        if row.canRestore {
            Button("Restore") { model.restore(row.id) }
                .buttonStyle(RosterButtonStyle())
                .fixedSize()
                .help("Restore this heat: back to Queued, or to Done if it has results")
        } else if model.editingHeat != row.id {
            let reason = "Only a queued heat can be changed."
            Button("Edit lanes") { model.beginEdit(row.id) }
                .buttonStyle(RosterButtonStyle())
                .fixedSize()
                .disabled(!row.isQueued)
                .help(row.isQueued ? "Change which cars run in this heat" : reason)
            TargetMenu {
                Button("Skip") { model.skip(row.id) }
                    .help("Leave this heat out of the run order")
                Button("Delete", role: .destructive, action: requestDelete)
                    .help("Void this heat if it was a mistake")
            } label: {
                Text("More")
            }
            .disabled(!row.isQueued)
            .help(row.isQueued ? "Skip or delete this heat" : reason)
        }
    }

    @ViewBuilder private var editFields: some View {
        ForEach(Array(row.cells.indices), id: \.self) { lane in
            TextField(
                model.editPlaceholder(lane),
                text: Binding(
                    get: { model.editText(lane) }, set: { model.setEditText(lane: lane, text: $0) })
            )
            .rosterField()
            .onSubmit { model.saveEdit() }
            .accessibilityLabel("Lane \(lane + 1) car")
            .frame(maxWidth: .infinity)
        }
    }

    private var editFooter: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let blocker = model.editBlocker {
                Text(blocker)
                    .font(Theme.font(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.color(.red))
            }
            if !model.pendingEditWarnings.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(model.warningLines, id: \.self) { line in
                        Text(line).font(Theme.font(size: 15, weight: .semibold))
                    }
                }
                .foregroundStyle(Theme.color(.chipAttentionText))
                .accessibilityElement(children: .combine)
                HStack {
                    Button("Save anyway") { model.confirmEdit() }
                        .buttonStyle(RosterButtonStyle(kind: .primary))
                        .help("Apply this edit even though it changes who races which lane")
                    Button("Go back") { model.declineWarnings() }
                        .buttonStyle(RosterButtonStyle())
                        .help("Keep editing the lanes")
                }
            } else {
                HStack {
                    Button("Save lanes") { model.saveEdit() }
                        .buttonStyle(RosterButtonStyle(kind: .primary))
                        .disabled(model.editBlocker != nil)
                        .help(model.editBlocker ?? "Save this heat's lanes")
                    Button("Cancel") { model.cancelEdit() }
                        .buttonStyle(RosterButtonStyle())
                        .keyboardShortcut(.cancelAction)
                        .help("Close without changing the heat (Escape)")
                }
            }
        }
    }
}
