import AppKit
import SwiftUI

@MainActor
enum CheckInSheetPDF {
    static func data(for pages: [CheckInSheetPage]) -> Data {
        let output = NSMutableData()
        var box = CGRect(origin: .zero, size: CheckInSheetLayout.pageSize)
        guard let consumer = CGDataConsumer(data: output),
            let context = CGContext(consumer: consumer, mediaBox: &box, nil)
        else { return Data() }
        for page in pages {
            let renderer = ImageRenderer(content: CheckInSheetPageView(page: page))
            renderer.proposedSize = ProposedViewSize(CheckInSheetLayout.pageSize)
            context.beginPDFPage(nil)
            renderer.render { _, draw in draw(context) }
            context.endPDFPage()
        }
        context.closePDF()
        return output as Data
    }
}
