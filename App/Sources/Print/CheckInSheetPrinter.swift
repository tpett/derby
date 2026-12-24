import AppKit
import SwiftUI

@MainActor
enum CheckInSheetPrinter {
    private final class PagedContainer: NSView {
        let pageCount: Int

        init(pages: [AnyView]) {
            pageCount = pages.count
            let size = CheckInSheetLayout.pageSize
            super.init(
                frame: NSRect(x: 0, y: 0, width: size.width, height: size.height * CGFloat(pages.count)))
            for (index, page) in pages.enumerated() {
                let host = NSHostingView(rootView: page)
                host.frame = NSRect(
                    x: 0, y: CGFloat(index) * size.height, width: size.width, height: size.height)
                addSubview(host)
            }
        }

        required init?(coder: NSCoder) { nil }

        override var isFlipped: Bool { true }

        override func knowsPageRange(_ range: NSRangePointer) -> Bool {
            range.pointee = NSRange(location: 1, length: pageCount)
            return true
        }

        override func rectForPage(_ page: Int) -> NSRect {
            let size = CheckInSheetLayout.pageSize
            return NSRect(x: 0, y: CGFloat(page - 1) * size.height, width: size.width, height: size.height)
        }
    }

    static func printSheet(_ pages: [CheckInSheetPage]) {
        printViews(
            pages.map { AnyView(CheckInSheetPageView(page: $0)) },
            jobTitle: pages.first?.title ?? "Check-in sheet")
    }

    static func printViews(_ pages: [AnyView], jobTitle: String) {
        let info = NSPrintInfo()
        info.paperSize = CheckInSheetLayout.pageSize
        info.topMargin = 0
        info.bottomMargin = 0
        info.leftMargin = 0
        info.rightMargin = 0
        info.horizontalPagination = .clip
        info.verticalPagination = .clip
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        let operation = NSPrintOperation(view: PagedContainer(pages: pages), printInfo: info)
        operation.jobTitle = jobTitle
        operation.run()
    }

    static func savePDF(_ pages: [CheckInSheetPage]) -> String? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "Check-in sheet.pdf"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do {
            try CheckInSheetPDF.data(for: pages).write(to: url, options: .atomic)
            return nil
        } catch {
            return "The check-in sheet could not be saved: \(error.localizedDescription)"
        }
    }
}
