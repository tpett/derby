import AppKit
import SwiftUI
import Vision

@testable import DerbyApp

/// Optional diagnostic: the text a reader would see, found by text recognition. Results depend on the macOS version,
/// so no ordinary test asserts on them.
@MainActor
enum TextRecognition {
    static func visibleText<V: View>(of view: V, size: CGSize) async throws -> [String] {
        let image = try await SnapshotRenderer.render(view, size: size)
        guard let cgImage = image.cgImage else { throw SnapshotError.noBitmap }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: cgImage).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    }
}
