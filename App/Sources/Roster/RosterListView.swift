import DerbyCore
import SwiftUI

struct RosterListView: View {
    @Bindable var model: RosterModel

    var body: some View {
        RosterCard {
            filters
            header
            if model.rows.isEmpty {
                Text(emptyText)
                    .foregroundStyle(Theme.color(.inkMuted))
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity)
            }
            ForEach(model.rows) { row in
                RosterRowView(row: row, selected: row.id == model.draft.entryID) {
                    model.perform(row.action, on: row.id)
                } select: {
                    model.edit(row.id)
                }
                .disabled(model.busyReason != nil)
                .help(model.busyReason ?? "")
            }
        }
    }

    private var emptyText: String {
        model.tiles.registered == 0 && model.rows.isEmpty
            ? "No racers yet." : "No racers match these filters."
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom, spacing: 12) {
                RosterFieldLabel(label: "Search racers") {
                    TextField("Name or car number", text: $model.filter.search)
                        .font(Theme.font(size: 17))
                        .rosterField()
                        .help("Search by racer name, car name or car number")
                        .accessibilityLabel("Search racers")
                }
                ForEach(RosterStatusFilter.allCases, id: \.self) { status in
                    Button(status.title) { model.filter.status = status }
                        .buttonStyle(RosterChipButtonStyle(selected: model.filter.status == status))
                        .help("Show \(status.title.lowercased()) cars")
                }
            }
            HStack(spacing: 12) {
                TargetPicker(
                    title: "Level", selection: $model.filter.level,
                    options: [TargetOption(RosterLevelFilter.all, "All levels")]
                        + model.levels.compactMap { level in
                            level.id.map { TargetOption(RosterLevelFilter.level($0), level.name) }
                        }
                )
                .frame(maxWidth: 240)
                .help("Show one program level")
                TargetPicker(
                    title: "Class", selection: $model.filter.racerClass,
                    options: RosterClassFilter.allCases.map { TargetOption($0, $0.title) }
                )
                .frame(maxWidth: 220)
                .help("Show Official or Open cars")
            }
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            column("CAR", width: 90)
            column("RACER", width: 170)
            column("CAR NAME", width: 190)
            column("LEVEL", width: 150)
            column("WEIGHT", width: 100)
            column("STATUS", width: 160)
            Spacer()
        }
        .padding(.horizontal, 12)
    }

    private func column(_ title: String, width: CGFloat) -> some View {
        Text(title)
            .font(Theme.font(size: 14, weight: .bold))
            .tracking(1.1)
            .foregroundStyle(Theme.color(.inkMuted))
            .frame(width: width, alignment: .leading)
    }
}

struct RosterRowView: View {
    let row: RosterRow
    let selected: Bool
    let act: () -> Void
    let select: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: select) {
                HStack(spacing: 0) {
                    cells
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 56)
            }
            .buttonStyle(TargetRowButtonStyle())
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Open \(row.racerName) for editing")
            .accessibilityValue(summary)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .help("Load \(row.racerName) into the form")
            Button(row.action.title, action: act)
                .buttonStyle(TargetLinkButtonStyle())
                .accessibilityLabel("\(row.action.title) \(row.racerName)")
                .help("\(row.action.title): \(row.racerName)")
        }
        .font(Theme.font(size: 17))
        .padding(.horizontal, 12)
        .frame(minHeight: 56)
        .background(
            selected ? Theme.color(.chipAttentionBackground) : Color.clear,
            in: RoundedRectangle(cornerRadius: 8)
        )
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.color(.tableLine)).frame(height: 1) }
        .accessibilityElement(children: .contain)
    }

    private var summary: String {
        [row.numberDescription, row.carName, row.levelText, row.weightDescription, row.chip.label]
            .filter { !$0.isEmpty }.joined(separator: ", ")
            + (row.isOverridden ? ", overridden: scheduled although not ready" : "")
    }

    private var cells: some View {
        HStack(spacing: 0) {
            Text(row.numberText)
                .font(CondensedFont.font(size: 24, weight: 800))
                .foregroundStyle(Theme.color(row.hasNumber ? .ink : .inkMuted))
                .frame(width: 90, alignment: .leading)
            Text(row.racerName).fontWeight(.semibold).frame(width: 170, alignment: .leading)
            Text(row.carName).frame(width: 190, alignment: .leading)
            Text(row.levelText).frame(width: 150, alignment: .leading)
            Text(row.weightText)
                .monospacedDigit()
                .foregroundStyle(Theme.color(row.weightText == "—" ? .inkMuted : .ink))
                .frame(width: 100, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                StatusChipView(chip: row.chip)
                if row.isOverridden {
                    Text("Overridden")
                        .font(Theme.font(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.color(.chipAttentionText))
                }
            }
            .frame(width: 160, alignment: .leading)
        }
        .foregroundStyle(Theme.color(.ink))
    }
}

struct RosterChipButtonStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.font(size: 15, weight: selected ? .bold : .semibold))
            .padding(.horizontal, 18)
            .frame(minHeight: RosterLayout.minControlHeight)
            .foregroundStyle(Theme.color(selected ? .cream : .ink))
            .background(selected ? Theme.color(.navy) : Color.clear, in: Capsule())
            .overlay(Capsule().stroke(Theme.color(selected ? .navy : .fieldLine), lineWidth: 2))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Capsule())
    }
}

extension RacerClass {
    var title: String { self == .official ? "Official" : "Open" }
}

extension BodyType {
    var title: String { self == .wood ? "Wood Block" : "3D-Printed / CNC" }
}

extension Inspection {
    var title: String {
        switch self {
        case .none: "Not inspected"
        case .passed: "Passed"
        case .failed: "Failed"
        }
    }
}
