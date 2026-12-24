import AppKit
import SwiftUI

struct CameraSheetHost: View {
    let onChooseFile: () -> Void
    @State private var provider: AVCaptureProvider
    @State private var model: CameraSheetModel

    init(attach: @escaping @MainActor (URL) async -> String?, onChooseFile: @escaping () -> Void) {
        let provider = AVCaptureProvider()
        _provider = State(initialValue: provider)
        _model = State(initialValue: CameraSheetModel(provider: provider, attach: attach))
        self.onChooseFile = onChooseFile
    }

    var body: some View {
        CameraSheetView(
            model: model,
            onChooseFile: onChooseFile,
            onOpenSystemSettings: Self.openCameraPrivacySettings
        ) {
            CameraPreview(session: provider.session)
        }
    }

    private static func openCameraPrivacySettings() {
        guard
            let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")
        else { return }
        NSWorkspace.shared.open(url)
    }
}
