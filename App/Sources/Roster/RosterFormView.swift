import AppKit
import DerbyCore
import SwiftUI
import UniformTypeIdentifiers

struct RosterFormView: View {
    @Bindable var model: RosterModel
    @FocusState private var focus: RosterModel.Focus?
    @State private var confirmsRemoval = false
    @State private var removalReason = ""
    @State private var asksOverrideReason = false
    @State private var overrideReason = ""

    var body: some View {
        RosterCard {
            fields
            if let busy = model.busyReason {
                Text(busy)
                    .font(Theme.font(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.color(.inkMuted))
            } else if let message = model.message {
                Text(message.text)
                    .font(Theme.font(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.color(message.isError ? .red : .chipGoodText))
            }
        }
        .onChange(of: model.focusRequest) { _, request in
            guard let request else { return }
            focus = request
            model.focusRequest = nil
        }
        .alert("Remove this racer?", isPresented: $confirmsRemoval) {
            TextField("Reason (optional)", text: $removalReason)
            Button("Remove", role: .destructive) {
                model.remove(reason: removalReason)
                removalReason = ""
            }
            Button("Cancel", role: .cancel) { removalReason = "" }
        } message: {
            Text("The car leaves the rankings. Its runs and heat lanes are kept.")
        }
        .alert(overrideTitle, isPresented: $asksOverrideReason) {
            TextField("Reason", text: $overrideReason)
            Button(overrideTitle) {
                model.setOverrideReady(model.overrideOffer == .mark, reason: overrideReason)
                overrideReason = ""
            }
            Button("Cancel", role: .cancel) { overrideReason = "" }
        } message: {
            Text("A reason is required. It is logged.")
        }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(model.hasLoadedCar ? "EDIT RACER" : "ADD RACER")
                    .font(CondensedFont.font(size: 28, weight: 700))
                Spacer()
                Text("Editable any time, including during racing")
                    .font(Theme.font(size: 14))
                    .foregroundStyle(Theme.color(.inkMuted))
            }
            HStack(alignment: .top, spacing: 14) {
                numberField.frame(width: 180)
                nameField("Racer name", text: $model.draft.racerName, focus: .name)
                nameField("Car name", text: $model.draft.carName, focus: .carName)
            }
            HStack(alignment: .top, spacing: 14) {
                levelPicker
                classPicker
                bodyPicker
            }
            HStack(alignment: .top, spacing: 24) {
                RosterPhotoView(model: model)
                    .frame(width: 220)
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top, spacing: 14) {
                        weightField.frame(width: 130)
                        inspectionPicker
                    }
                    if model.draftChip == .overLimit {
                        HStack(spacing: 8) {
                            StatusChipView(chip: .overLimit)
                            Text("Over the weight limit. Saving is still allowed.")
                                .font(Theme.font(size: 14))
                                .foregroundStyle(Theme.color(.inkMuted))
                        }
                    }
                    moveToOpen
                    Text(
                        "Leave the car number blank to register the car now and use Assign numbers later. Duplicates are refused."
                    )
                    .font(Theme.font(size: 14))
                    .foregroundStyle(Theme.color(.inkMuted))
                }
            }
            actions
        }
        .disabled(model.busyReason != nil)
    }

    private var numberField: some View {
        RosterFieldLabel(label: "Car number") {
            TextField("Unassigned", text: $model.draft.carNumber)
                .font(CondensedFont.font(size: 26, weight: 800))
                .rosterField(invalid: model.draft.number == .invalid)
                .focused($focus, equals: .number)
                .onSubmit {
                    model.submitCarNumber()
                    focus = model.draft.entryID == nil ? .name : .weight
                }
                .help("Type a car number and press Return to load that racer")
                .accessibilityLabel("Car number")
        }
    }

    private func nameField(
        _ label: String, text: Binding<String>, focus field: RosterModel.Focus
    ) -> some View {
        RosterFieldLabel(label: label) {
            TextField("", text: text)
                .font(Theme.font(size: 17))
                .rosterField()
                .focused($focus, equals: field)
                .help(label)
                .accessibilityLabel(label)
        }
    }

    private var weightField: some View {
        RosterFieldLabel(label: "Weight (oz)") {
            TextField("", text: $model.draft.weight)
                .font(Theme.font(size: 17))
                .rosterField(invalid: model.draft.problem == .invalidWeight)
                .focused($focus, equals: .weight)
                .help("Weight in ounces, such as 4.96. Over the limit still saves.")
                .accessibilityLabel("Weight in ounces")
        }
    }

    private var levelPicker: some View {
        RosterFieldLabel(label: "Program level") {
            TargetPicker(
                title: "Program level", selection: $model.draft.levelID,
                options: (model.draft.racerClass == .open ? [TargetOption(LevelID?.none, "None")] : [])
                    + model.levelChoices.map { TargetOption($0.id, $0.name) }
            )
            .help("Required for Official cars, optional for Open")
        }
    }

    private var classPicker: some View {
        RosterFieldLabel(label: "Class") {
            TargetPicker(
                title: "Class", selection: $model.draft.racerClass,
                options: model.classChoices.map { TargetOption($0, $0.title) }
            )
            .help("Official or Open class")
        }
    }

    private var bodyPicker: some View {
        RosterFieldLabel(label: "Body type") {
            TargetPicker(
                title: "Body type", selection: $model.draft.bodyType,
                options: BodyType.allCases.map { TargetOption($0, $0.title) }
            )
            .help("Wood block or 3D-printed / CNC")
        }
    }

    private var inspectionPicker: some View {
        RosterFieldLabel(label: "Inspection") {
            TargetPicker(
                title: "Inspection", selection: $model.draft.inspection,
                options: Inspection.allCases.map { TargetOption($0, $0.title) }
            )
            .help("Inspection result")
        }
    }

    @ViewBuilder private var moveToOpen: some View {
        if let offer = model.moveToOpenOffer {
            HStack {
                Button("Move to Open class") { Task { await model.moveToOpen() } }
                    .buttonStyle(RosterButtonStyle())
                    .disabled(offer != .available)
                    .help(
                        offer == .available
                            ? "Save this car and move it to the Open class, keeping its level"
                            : unavailableReason(offer))
                Text("This car failed inspection.")
                    .font(Theme.font(size: 14))
                    .foregroundStyle(Theme.color(.inkMuted))
            }
        }
    }

    private var overrideTitle: String {
        model.overrideOffer == .clear ? "Clear override" : "Mark ready anyway"
    }

    private var overrideBlocker: String? {
        if case .unavailable(let reason) = model.overrideOffer { return reason }
        return nil
    }

    private var overrideHelp: String {
        if let blocker = overrideBlocker { return blocker }
        return model.overrideOffer == .clear
            ? "Require this car to pass the check-in rules again (Command-Shift-O)"
            : "Let this car be scheduled although it is not Ready; a reason is logged (Command-Shift-O)"
    }

    private func unavailableReason(_ offer: RosterModel.MoveToOpenOffer) -> String {
        if case .unavailable(let reason) = offer { return reason }
        return ""
    }

    private var actions: some View {
        HStack(spacing: 12) {
            Button("Save racer") { Task { await model.save() } }
                .buttonStyle(RosterButtonStyle(kind: .primary))
                .keyboardShortcut("s", modifiers: .command)
                .disabled(model.saveBlocker != nil)
                .help(model.saveBlocker ?? "Save the racer and mark the car present (Command-S)")
            if model.isLoadedCarWithdrawn {
                Button("Reinstate racer") { model.reinstate() }
                    .buttonStyle(RosterButtonStyle())
                    .help("Put the withdrawn car back in the race")
            } else {
                Button("Withdraw racer") { model.withdraw() }
                    .buttonStyle(RosterButtonStyle(kind: .destructive))
                    .disabled(!model.canWithdraw)
                    .help(
                        model.canWithdraw
                            ? "Withdraw the car; its heat lanes stay empty"
                            : "Load a racer first")
            }
            Button(overrideTitle) { asksOverrideReason = true }
                .buttonStyle(RosterButtonStyle())
                .keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(overrideBlocker != nil)
                .help(overrideHelp)
            Button("Remove racer") { confirmsRemoval = true }
                .buttonStyle(RosterButtonStyle(kind: .destructive))
                .disabled(!model.hasLoadedCar)
                .help(
                    model.hasLoadedCar
                        ? "Remove the car from the rankings" : "Load a racer first")
        }
    }
}

struct RosterPhotoView: View {
    let model: RosterModel
    @State private var isTargeted = false
    @State private var showsCamera = false

    var body: some View {
        VStack(spacing: 12) {
            preview
                .frame(height: 165)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(
                    RoundedRectangle(cornerRadius: 14).stroke(
                        Theme.color(isTargeted ? .orange : .fieldLine),
                        style: StrokeStyle(lineWidth: 2, dash: [6]))
                )
                .dropDestination(for: URL.self) { urls, _ in
                    guard let url = urls.first(where: \.isFileURL) else { return false }
                    Task { await model.attachPhoto(from: url) }
                    return true
                } isTargeted: {
                    isTargeted = $0
                }
                .accessibilityLabel("Car photo")
            Button("Take photo…") { showsCamera = true }
                .buttonStyle(RosterButtonStyle(kind: .primary))
                .frame(maxWidth: .infinity)
                .disabled(model.busyReason != nil)
                .help(model.busyReason ?? "Take a photo of the car with a camera")
            Button("Choose file…", action: choose)
                .buttonStyle(RosterButtonStyle())
                .frame(maxWidth: .infinity)
                .help("Choose a photo of the car, or drop an image on the preview")
        }
        .sheet(isPresented: $showsCamera) {
            CameraSheetHost(
                attach: { url in
                    await model.attachCapture(from: url)
                        ? nil : model.message?.text ?? "The photo was not saved."
                },
                onChooseFile: choose)
        }
    }

    @ViewBuilder private var preview: some View {
        if let url = model.photoURL {
            AsyncImage(url: url) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Color.clear
            }
        } else {
            Text("Car photo preview\nDrop an image here")
                .multilineTextAlignment(.center)
                .font(Theme.font(size: 15, weight: .semibold))
                .foregroundStyle(Theme.color(.inkMuted))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.color(.photoPreviewStripe))
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Choose a photo of the car"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await model.attachPhoto(from: url) }
    }
}
