import SwiftUI

struct CameraSheetView<Preview: View>: View {
    let model: CameraSheetModel
    let onChooseFile: () -> Void
    let onOpenSystemSettings: () -> Void
    @ViewBuilder let preview: Preview
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Take Photo")
                .font(CondensedFont.font(size: 28))
            if !model.cameras.isEmpty { picker }
            stage
                .aspectRatio(CameraFraming.aspectRatio, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .background(Theme.color(.navyDarkest))
                .clipShape(RoundedRectangle(cornerRadius: 14))
            if let message = model.message {
                Text(message)
                    .font(Theme.font(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.color(.red))
                    .accessibilityLabel("Error: \(message)")
            }
            actions
        }
        .padding(24)
        .frame(width: 560)
        .background(Theme.color(.paper))
        .task { await model.open() }
        .onDisappear { model.close() }
        .background(WindowCloseObserver(onClose: model.close))
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            model.close()
        }
        .onChange(of: model.isFinished) { _, finished in
            if finished { dismiss() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.refreshAuthorization() }
        }
    }

    private var picker: some View {
        RosterFieldLabel(label: "Camera") {
            TargetPicker(
                title: "Camera",
                selection: Binding(
                    get: { model.selectedID ?? "" },
                    set: { id in Task { await model.select(id) } }),
                options: model.cameras.map { TargetOption($0.id, $0.pickerTitle) })
        }
    }

    @ViewBuilder private var stage: some View {
        if let problem = model.problem {
            VStack(spacing: 12) {
                Image(systemName: "video.slash").font(.system(size: 36))
                    .accessibilityHidden(true)
                Text(problem.title)
                    .font(Theme.font(size: 20, weight: .bold))
                Text(problem.detail)
                    .font(Theme.font(size: 15))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    if model.needsSystemSettings {
                        Button("Open System Settings", action: onOpenSystemSettings)
                            .buttonStyle(RosterButtonStyle(kind: .onDark))
                            .fixedSize()
                            .help("Open the Camera privacy settings")
                    }
                    Button("Try again") { Task { await model.retry() } }
                        .buttonStyle(RosterButtonStyle(kind: .onDark))
                        .fixedSize()
                        .help("Look for the camera again")
                }
            }
            .foregroundStyle(Theme.color(.cream))
            .padding(24)
        } else {
            ZStack {
                preview
                if model.phase == .starting {
                    Text("Starting the camera…")
                        .font(Theme.font(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.color(.cream))
                }
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 12) {
            Button("Choose file instead…") {
                model.close()
                dismiss()
                onChooseFile()
            }
            .buttonStyle(RosterButtonStyle())
            .help("Pick a photo from disk instead of using a camera")
            Spacer()
            Button("Cancel") { dismiss() }
                .buttonStyle(RosterButtonStyle())
                .keyboardShortcut(.cancelAction)
            Button("Take photo") { Task { await model.capture() } }
                .buttonStyle(RosterButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
                .disabled(model.captureBlocker != nil)
                .help(model.captureBlocker ?? "Take the photo (Return)")
        }
    }
}
