import DerbyCore
import SwiftUI

struct CompletedHeatsCard: View {
    let model: RaceControlModel
    var focus: FocusState<FocusField?>.Binding

    var body: some View {
        let rows = model.completed
        RosterCard {
            Text("COMPLETED HEATS").font(CondensedFont.font(size: 28, weight: 800))
            if rows.isEmpty {
                Text("Accepted heats appear here, newest first.")
                    .font(Theme.font(size: 16))
                    .foregroundStyle(Theme.color(.inkMuted))
            }
            ForEach(rows) { row in
                CompletedRow(model: model, row: row, focus: focus)
                Divider()
            }
        }
    }
}

private struct CompletedRow: View {
    let model: RaceControlModel
    let row: CompletedHeatRow
    var focus: FocusState<FocusField?>.Binding

    var body: some View {
        let expanded = model.isExpanded(heat: row.id)
        let editing = model.editingHeat == row.id
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    heading(expanded: expanded, wraps: false)
                    Spacer(minLength: 0)
                    if !editing { actions }
                }
                VStack(alignment: .leading, spacing: 0) {
                    heading(expanded: expanded, wraps: true)
                    if !editing { actions }
                }
            }
            if expanded {
                ForEach(editing ? model.editedCells(heat: row.id) : row.cells) { cell in
                    cellView(cell, editing: editing)
                }
                if row.canSwap, !editing, model.swapHeat != row.id {
                    Button("Swap lanes") { model.beginSwap(heat: row.id) }
                        .buttonStyle(TargetLinkButtonStyle())
                        .help("Correct which car was in which lane")
                }
                if model.swapHeat == row.id {
                    SwapPicker(
                        model: model,
                        lanes: model.snapshot.schedule.heats.first { $0.id == row.id }
                            .map(model.swapChoices) ?? [])
                }
                if editing { editControls }
            }
        }
    }

    private func heading(expanded: Bool, wraps: Bool) -> some View {
        let busy = model.editingHeat == row.id || model.swapHeat == row.id
        return Button {
            model.toggleExpanded(heat: row.id)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: expanded ? "chevron.down" : "chevron.right").font(.system(size: 12, weight: .bold))
                    .frame(width: 14)
                    .accessibilityHidden(true)
                Text(row.title)
                    .font(Theme.font(size: 18, weight: .bold))
                    .multilineTextAlignment(.leading)
                HeatStatusChip(status: row.status)
                if !row.counts {
                    Text("Does not count").font(Theme.font(size: 13)).foregroundStyle(Theme.color(.inkMuted))
                }
            }
            .fixedSize(horizontal: !wraps, vertical: true)
        }
        .buttonStyle(TargetRowButtonStyle())
        .disabled(busy)
        .accessibilityLabel(row.title)
        .accessibilityValue(row.disclosureValue(expanded: expanded))
        .accessibilityHint(row.disclosureHint(expanded: expanded, busy: busy) ?? "")
        .help(busy ? "\(row.title). Finish or cancel the change to hide the lanes" : row.tooltip(expanded: expanded))
    }

    private var editControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let blocker = model.editBlocker {
                Text(blocker).font(Theme.font(size: 14)).foregroundStyle(Theme.color(.red))
            }
            HStack {
                Button("Save times") { model.saveEdit() }
                    .buttonStyle(RosterButtonStyle(kind: .primary))
                    .disabled(model.editBlocker != nil)
                    .help(model.editBlocker ?? "Save the corrected times")
                Button("Cancel") { model.cancelEdit() }
                    .buttonStyle(RosterButtonStyle())
                    .keyboardShortcut(.cancelAction)
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 0) {
            if row.canEditTimes {
                Button("Edit times") { model.beginEdit(heat: row.id) }
                    .buttonStyle(TargetLinkButtonStyle())
                    .help("Correct this heat's times or outcomes")
            }
            if row.canRerun {
                Button("Re-run") { model.rerun(heat: row.id) }
                    .buttonStyle(TargetLinkButtonStyle())
                    .help("Add a one-off heat with the same cars in the same lanes")
            }
            if row.canVoid {
                Button("Void") { model.voidHeat(row.id) }
                    .buttonStyle(TargetLinkButtonStyle(destructive: true))
                    .help("Stop this heat's runs from counting. You can restore it.")
            }
            if row.canRestore {
                Button("Restore") { model.restoreHeat(row.id) }
                    .buttonStyle(TargetLinkButtonStyle())
                    .help("Count this heat's runs again")
            }
        }
    }

    private func cellView(_ cell: CompletedLaneCell, editing: Bool) -> some View {
        HStack(spacing: 10) {
            Text("L\(cell.lane)").font(Theme.font(size: 14, weight: .bold)).frame(width: 28)
            Text(cell.car).font(Theme.font(size: 15, weight: .semibold)).frame(width: 80, alignment: .leading)
            if editing, cell.hasRun {
                TextField(
                    "Time",
                    text: Binding(
                        get: { model.editDraft(lane: cell.lane).time },
                        set: { model.setEditTime(lane: cell.lane, $0) })
                )
                .rosterField()
                .frame(width: 110)
                .focused(focus, equals: .completed(heat: row.id, lane: cell.lane))
                .onSubmit { focus.wrappedValue = nil }
                .disabled(model.editDraft(lane: cell.lane).outcome != .finished)
                .accessibilityLabel("Lane \(cell.lane) time in seconds")
                TargetPicker(
                    title: "Lane \(cell.lane) outcome",
                    selection: Binding(
                        get: { model.editDraft(lane: cell.lane).outcome },
                        set: { model.setEditOutcome(lane: cell.lane, $0) }),
                    options: CompletedHeats.outcomeOptions
                )
                .frame(width: 124)
            } else {
                Text(cell.time).font(Theme.font(size: 15).monospacedDigit())
            }
            if let place = cell.place {
                Text("place \(place)").font(Theme.font(size: 13)).foregroundStyle(Theme.color(.inkMuted))
            }
            Spacer(minLength: 0)
            if !editing, row.canRerun, let entry = cell.entry, cell.hasRun {
                Button("Re-run car") { model.rerunCar(entry, in: row.id) }
                    .buttonStyle(TargetLinkButtonStyle())
                    .help("Add a one-off heat with only this car, in the same lane")
            }
        }
        .accessibilityElement(children: .contain)
    }
}
