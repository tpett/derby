import DerbyTimer
import SwiftUI

struct TimerProfileEditor: View {
    @Bindable var model: TimerLabModel

    private static let bauds = [1200, 2400, 4800, 9600, 19200, 38400, 57600, 115200]

    var body: some View {
        RosterCard {
            Text("PROFILE DETAILS").font(CondensedFont.font(size: 28, weight: 700))
            if model.isBuiltInSelected {
                Text("Built-in profiles are read-only. Duplicate one to change it.")
                    .font(Theme.font(size: 14, weight: .semibold)).foregroundStyle(Theme.color(.inkMuted))
            }
            Group {
                LabTextField(label: "Name", model: model, field: "name", text: $model.draft.name)
                LabTextField(label: "Notes", model: model, field: "notes", text: $model.draft.notes)
                serial
                framing
                reading
                commands
                rules
            }
            .disabled(model.isBuiltInSelected)
        }
    }

    private var baudOptions: [TargetOption<Int>] {
        let current = model.draft.serial.baudRate
        let rates = Self.bauds.contains(current) ? Self.bauds : (Self.bauds + [current]).sorted()
        return rates.map { TargetOption($0, "\($0) baud") }
    }

    private var serial: some View {
        LabSection(title: "Serial port") {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 12) {
                RosterFieldLabel(label: "Speed") {
                    TargetPicker(title: "Speed", selection: $model.draft.serial.baudRate, options: baudOptions)
                }
                RosterFieldLabel(label: "Data bits") {
                    TargetPicker(
                        title: "Data bits", selection: $model.draft.serial.dataBits,
                        options: [5, 6, 7, 8].map { TargetOption($0, "\($0)") })
                }
                RosterFieldLabel(label: "Parity") {
                    TargetPicker(
                        title: "Parity", selection: $model.draft.serial.parity,
                        options: SerialSettings.Parity.allCases.map { TargetOption($0, $0.rawValue.capitalized) })
                }
                RosterFieldLabel(label: "Stop bits") {
                    TargetPicker(
                        title: "Stop bits", selection: $model.draft.serial.stopBits,
                        options: [1, 2].map { TargetOption($0, "\($0)") })
                }
            }
            ForEach(model.issues.filter { $0.field.hasPrefix("serial") }, id: \.self) { issue in
                Text(issue.message).font(Theme.font(size: 13, weight: .semibold)).foregroundStyle(Theme.color(.red))
            }
            Text(
                "Only the speed is applied to the port today. Data bits, parity and stop bits are saved for the driver."
            )
            .font(Theme.font(size: 13)).foregroundStyle(Theme.color(.inkMuted))
        }
    }

    private var terminators: Binding<String> {
        Binding(
            get: { model.draft.framing.terminators.joined(separator: ", ") },
            set: {
                model.draft.framing.terminators =
                    $0.split(separator: ",", omittingEmptySubsequences: false)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
            })
    }

    private var framing: some View {
        LabSection(title: "Where one message ends") {
            TargetPicker(
                title: "Framing", selection: $model.draft.framing.kind,
                options: ProfileFraming.Kind.allCases.map { TargetOption($0, $0.title) })
            switch model.draft.framing.kind {
            case .delimited:
                LabTextField(
                    label: "Line terminators, separated by commas", model: model, field: "framing.terminators",
                    text: terminators, prompt: "\\r, \\n", mono: true)
            case .fixedLength:
                LabTextField(
                    label: "Bytes per message", model: model, field: "framing.length",
                    text: $model.draft.framing.length.asText, mono: true)
            case .startEnd:
                LabTextField(
                    label: "Start bytes", model: model, field: "framing.start", text: $model.draft.framing.start,
                    prompt: "\\x02", mono: true)
                LabTextField(
                    label: "End bytes", model: model, field: "framing.end", text: $model.draft.framing.end,
                    prompt: "\\x03", mono: true)
            }
        }
    }

    private var noTimeMilliseconds: Binding<String> {
        Binding(
            get: { model.draft.noTimeAtOrAbove.map { String($0 / 1000) } ?? "" },
            set: { text in
                if text.isEmpty {
                    model.draft.noTimeAtOrAbove = nil
                } else if let ms = Int(text) {
                    model.draft.noTimeAtOrAbove = ms * 1000
                }
            })
    }

    private var reading: some View {
        LabSection(title: "Reading times and lanes") {
            RosterFieldLabel(label: "Times are sent as") {
                TargetPicker(
                    title: "Time unit", selection: $model.draft.timeUnit,
                    options: TimeUnit.allCases.map { TargetOption($0, $0.title) })
            }
            LabTextField(
                label: "Times at or above this many milliseconds mean no time (blank keeps every time)", model: model,
                field: "noTimeAtOrAbove", text: noTimeMilliseconds, prompt: "9999", mono: true)
            TargetToggle("Timer lanes run in reverse order", isOn: $model.draft.laneMap.reversed)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 12) {
                LabTextField(
                    label: "Lanes on the timer", model: model, field: "laneMap.laneCount",
                    text: $model.draft.laneMap.laneCount.asText, mono: true)
                LabTextField(
                    label: "Add to each lane number", model: model, field: "laneMap.offset",
                    text: $model.draft.laneMap.offset.asText, mono: true)
            }
        }
    }

    private var arm: Binding<ArmCommands> {
        Binding(
            get: { model.draft.commands.arm ?? ArmCommands() },
            set: { next in
                let empty = next.clearMasks == nil && next.maskLane == nil && next.finally == nil
                model.draft.commands.arm = empty ? nil : next
            })
    }

    private var commands: some View {
        LabSection(title: "Commands sent to the timer") {
            LabTextField(
                label: "Reset", model: model, field: "commands.reset", text: $model.draft.commands.reset.orEmpty,
                prompt: "none", mono: true)
            LabTextField(
                label: "Force end", model: model, field: "commands.forceEnd",
                text: $model.draft.commands.forceEnd.orEmpty, prompt: "none", mono: true)
            LabTextField(
                label: "When the port opens", model: model, field: "commands.connect",
                text: $model.draft.commands.connect.orEmpty, prompt: "none", mono: true)
            TargetToggle("The timer replies with its name", isOn: $model.draft.expectsIdentification)
            LabTextField(
                label: "Arm: first, clear lane masks", model: model, field: "commands.arm.clearMasks",
                text: arm.clearMasks.orEmpty, prompt: "none", mono: true)
            LabTextField(
                label: "Arm: for each empty lane ({lane} {letter} {lowerLetter})", model: model,
                field: "commands.arm.maskLane", text: arm.maskLane.orEmpty, prompt: "none", mono: true)
            LabTextField(
                label: "Arm: lanes to consider", model: model, field: "commands.arm.maskLaneCount",
                text: arm.maskLaneCount.asText, mono: true)
            LabTextField(
                label: "Arm: last", model: model, field: "commands.arm.finally", text: arm.finally.orEmpty,
                prompt: "none", mono: true)
        }
    }

    private var rules: some View {
        LabSection(title: "How each line is read") {
            if let message = model.message(for: "rules") {
                Text(message).font(Theme.font(size: 13, weight: .semibold)).foregroundStyle(Theme.color(.red))
            }
            ForEach(Array(model.draft.rules.indices), id: \.self) { index in
                ruleEditor(index)
            }
            TargetMenu("Add a rule") {
                ForEach(LineRule.Kind.allCases, id: \.self) { kind in
                    Button(kind.title) { addRule(kind) }
                }
            }
        }
    }

    private func addRule(_ kind: LineRule.Kind) {
        model.draft.rules.append(
            LineRule(kind: kind, result: kind.readsResults ? ResultTemplate(entry: "{lane}={time}") : nil))
    }

    private func ruleEditor(_ index: Int) -> some View {
        let path = "rules[\(index)]"
        let rule = $model.draft.rules[index]
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                TargetPicker(
                    title: "Rule \(index + 1) kind", selection: rule.kind,
                    options: LineRule.Kind.allCases.map { TargetOption($0, $0.title) })
                Spacer()
                Button("Remove") { model.draft.rules.remove(at: index) }
                    .buttonStyle(RosterButtonStyle(kind: .destructive))
            }
            LabTextField(
                label: "Line starts with", model: model, field: "\(path).lead", text: rule.lead,
                prompt: "anything", mono: true)
            TargetToggle("The whole line is exactly this", isOn: rule.exact)
            if rule.wrappedValue.kind.readsResults {
                resultEditor(index, path: path)
            }
        }
        .padding(14)
        .background(Theme.color(.paper), in: RoundedRectangle(cornerRadius: 12))
    }

    private func resultEditor(_ index: Int, path: String) -> some View {
        let template = Binding<ResultTemplate>(
            get: { model.draft.rules[index].result ?? ResultTemplate(entry: "") },
            set: { model.draft.rules[index].result = $0 })
        return VStack(alignment: .leading, spacing: 12) {
            LabTextField(
                label: "Each result looks like ({lane} {time} {place?} {ws} {link} {word})", model: model,
                field: "\(path).result.entry", text: template.entry, mono: true)
            LabTextField(
                label: "Between results", model: model, field: "\(path).result.separator", text: template.separator,
                mono: true)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 12) {
                RosterFieldLabel(label: "Lane is written as") {
                    TargetPicker(
                        title: "Lane labels", selection: template.laneLabels,
                        options: LaneLabels.allCases.map { TargetOption($0, $0.title) })
                }
                RosterFieldLabel(label: "Place is written as") {
                    TargetPicker(
                        title: "Place style", selection: template.placeStyle,
                        options: PlaceStyle.allCases.map { TargetOption($0, $0.title) })
                }
                LabTextField(
                    label: "Decimals in the time (blank if it varies)", model: model,
                    field: "\(path).result.timeDecimals", text: template.timeDecimals.asText, mono: true)
            }
            TargetToggle("Place cars by their order in the line", isOn: template.placeFromOrder)
        }
    }
}
