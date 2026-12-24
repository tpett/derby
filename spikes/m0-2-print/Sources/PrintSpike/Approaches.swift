import AppKit
import SwiftUI

// MARK: Approach A: NSPrintOperation over a paginated NSView.
// One NSHostingView per page stacked inside a container; the container
// answers knowsPageRange/rectForPage so each printed page is one hosted page.

final class PagedContainer: NSView {
    let pageCount: Int
    init(pages: [SheetPage]) {
        pageCount = pages.count
        super.init(frame: NSRect(x: 0, y: 0, width: pageSize.width, height: pageSize.height * CGFloat(pages.count)))
        for (i, p) in pages.enumerated() {
            let host = NSHostingView(rootView: p)
            host.frame = NSRect(x: 0, y: CGFloat(i) * pageSize.height, width: pageSize.width, height: pageSize.height)
            addSubview(host)
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func knowsPageRange(_ range: NSRangePointer) -> Bool {
        range.pointee = NSRange(location: 1, length: pageCount)
        return true
    }
    override func rectForPage(_ page: Int) -> NSRect {
        NSRect(x: 0, y: CGFloat(page - 1) * pageSize.height, width: pageSize.width, height: pageSize.height)
    }
}

func printInfo(saveTo url: URL) -> NSPrintInfo {
    let info = NSPrintInfo()
    info.paperSize = pageSize
    info.topMargin = 0; info.bottomMargin = 0; info.leftMargin = 0; info.rightMargin = 0
    info.horizontalPagination = .clip
    info.verticalPagination = .clip
    info.isHorizontallyCentered = false
    info.isVerticallyCentered = false
    info.jobDisposition = .save
    info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
    return info
}

func runPrint(view: NSView, info: NSPrintInfo) -> Bool {
    let op = NSPrintOperation(view: view, printInfo: info)
    op.showsPrintPanel = false
    op.showsProgressPanel = false
    return op.run()
}

@MainActor func approachA(pages: [SheetPage], url: URL) -> Bool {
    runPrint(view: PagedContainer(pages: pages), info: printInfo(saveTo: url))
}

// MARK: Approach A2 (control): one tall hosted view, let AppKit auto-paginate.
// Header cannot repeat and rows can be cut at a page boundary.

struct TallSheet: View {
    let rows: [Row]
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("SPIKE DERBY").font(.system(size: 22, weight: .bold))
            Text("No. / Racer / Car").font(.system(size: 12, weight: .semibold))
            ForEach(rows) { r in
                Text("\(r.number)  \(r.racer)  \(r.car)").font(.system(size: 12)).frame(height: 32)
            }
        }
        .padding(48)
        .frame(width: pageSize.width, alignment: .topLeading)
        .background(Color.white)
    }
}

@MainActor func approachA2(rows: [Row], url: URL) -> Bool {
    let host = NSHostingView(rootView: TallSheet(rows: rows))
    host.frame = NSRect(origin: .zero, size: host.fittingSize)
    let info = printInfo(saveTo: url)
    info.verticalPagination = .automatic
    return runPrint(view: host, info: info)
}

// MARK: Approach B: one hosted page rendered per PDF page into a CGContext.

@MainActor func approachB(pages: [SheetPage], url: URL) -> Bool {
    var box = CGRect(origin: .zero, size: pageSize)
    guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return false }
    for p in pages {
        let renderer = ImageRenderer(content: p)
        renderer.proposedSize = ProposedViewSize(pageSize)
        ctx.beginPDFPage(nil)
        renderer.render { size, draw in
            ctx.translateBy(x: (pageSize.width - size.width) / 2, y: (pageSize.height - size.height) / 2)
            draw(ctx)
        }
        ctx.endPDFPage()
    }
    ctx.closePDF()
    return true
}
