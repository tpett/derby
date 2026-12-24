@preconcurrency import AVFoundation
import AppKit
import SwiftUI

/// The one place that decides how the live view is framed. The photo pipeline crops saved photos
/// to 4:3 from the centre, so the preview shows the same area.
enum CameraFraming {
    static let aspectRatio: CGFloat = 4.0 / 3
    static let gravity: AVLayerVideoGravity = .resizeAspectFill
}

/// Fills its frame with the camera image.
struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = CameraFraming.gravity
        layer.frame = view.bounds
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        view.layer?.addSublayer(layer)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
