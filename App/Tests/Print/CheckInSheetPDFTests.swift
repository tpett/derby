import DerbyCore
import PDFKit
import XCTest

@testable import DerbyApp

@MainActor
final class CheckInSheetPDFTests: XCTestCase {
    private func document(
        _ roster: [Entry], title: String = "Synthetic Derby"
    ) throws -> PDFDocument {
        let pages = CheckInSheetPaginator.pages(
            title: title, roster: roster, levels: rosterLevels, weightLimit: rosterLimit)
        return try XCTUnwrap(PDFDocument(data: CheckInSheetPDF.data(for: pages)))
    }

    private func text(_ document: PDFDocument, page: Int) -> String {
        document.page(at: page)?.string ?? ""
    }

    private func roster(_ count: Int) -> [Entry] {
        (0..<count).map { rosterEntry(Int64($0 + 1), number: $0 + 1, racer: "Racer \($0 + 1)") }
    }

    func testPDFPageCountMatchesTheRoster() throws {
        let size = CheckInSheetPaginator.rowsPerPage
        for (count, expected) in [(0, 1), (1, 1), (size, 1), (size + 1, 2), (3 * size, 3)] {
            XCTAssertEqual(try document(roster(count)).pageCount, expected, "\(count) rows")
        }
    }

    func testEveryPageShowsTheUppercasedTitleAndItsPageNumber() throws {
        let doc = try document(roster(CheckInSheetPaginator.rowsPerPage * 2 + 1), title: "Pack 12 Derby")
        XCTAssertEqual(doc.pageCount, 3)
        for index in 0..<3 {
            let page = text(doc, page: index)
            XCTAssertTrue(page.contains("PACK 12 DERBY"), page)
            XCTAssertTrue(page.contains("Page \(index + 1) of 3"), page)
        }
    }

    func testRowsLandOnTheirOwnPage() throws {
        let size = CheckInSheetPaginator.rowsPerPage
        let doc = try document(roster(size + 1))
        XCTAssertTrue(text(doc, page: 0).contains("Racer 1\n") || text(doc, page: 0).contains("Racer 1 "))
        XCTAssertFalse(text(doc, page: 0).contains("Racer \(size + 1)"))
        XCTAssertTrue(text(doc, page: 1).contains("Racer \(size + 1)"))
    }

    func testAnEmptyRosterPrintsTheMessageAndPageOneOfOne() throws {
        let page = text(try document([]), page: 0)
        XCTAssertTrue(page.contains("No racers registered yet."), page)
        XCTAssertTrue(page.contains("Page 1 of 1"), page)
    }

    func testThePageHasNoImagesSoNoLogoCanPrint() throws {
        let doc = try document(roster(3))
        let page = try XCTUnwrap(doc.page(at: 0)?.pageRef)
        var resources: CGPDFDictionaryRef?
        var xObjects: CGPDFDictionaryRef?
        if let dictionary = page.dictionary,
            CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources), let resources
        {
            XCTAssertFalse(CGPDFDictionaryGetDictionary(resources, "XObject", &xObjects))
        }
    }

    func testALongNameIsTruncatedInsteadOfWrappingOrOverflowing() throws {
        let long = String(repeating: "Wolfgang", count: 30)
        var entries = roster(CheckInSheetPaginator.rowsPerPage)
        entries[0] = rosterEntry(1, number: 1, racer: long, car: long)
        let doc = try document(entries)
        XCTAssertEqual(doc.pageCount, 1)
        let page = text(doc, page: 0)
        XCTAssertTrue(page.contains("Wolfgang"))
        XCTAssertFalse(page.contains(long))
        XCTAssertTrue(page.contains("Page 1 of 1"))
        XCTAssertTrue(page.contains("Racer \(CheckInSheetPaginator.rowsPerPage)"))
    }

    func testEveryGlyphIsSetInOpenSansAndLabelsAreCapitals() throws {
        let doc = try document(roster(3))
        let attributed = try XCTUnwrap(doc.page(at: 0)?.attributedString)
        var names = Set<String>()
        attributed.enumerateAttribute(.font, in: NSRange(location: 0, length: attributed.length)) {
            value, _, _ in
            if let font = value as? NSFont { names.insert(font.fontName) }
        }
        XCTAssertFalse(names.isEmpty)
        XCTAssertTrue(names.allSatisfy { $0.contains("OpenSans") }, "\(names)")
        let page = text(doc, page: 0)
        for label in ["NO.", "RACER", "CAR", "LEVEL", "HERE", "WEIGHT", "CHECK-IN SHEET"] {
            XCTAssertTrue(page.contains(label), label)
        }
    }
}

@MainActor
final class CheckInSheetGeometryTests: XCTestCase {
    private let content = CGRect(x: 48, y: 48, width: 612 - 96, height: 792 - 96)

    /// Black-ish pixels of the page as a top-left-origin grid.
    private func ink(for entries: [Entry]) throws -> (width: Int, height: Int, dark: (Int, Int) -> Bool) {
        let pages = CheckInSheetPaginator.pages(
            title: "Synthetic Derby", roster: entries, levels: rosterLevels, weightLimit: rosterLimit)
        let pdf = try XCTUnwrap(PDFDocument(data: CheckInSheetPDF.data(for: pages)))
        let page = try XCTUnwrap(pdf.page(at: 0)?.pageRef)
        let width = 612
        let height = 792
        var pixels = [UInt8](repeating: 255, count: width * height)
        let context = try XCTUnwrap(
            CGContext(
                data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.drawPDFPage(page)
        let snapshot = pixels
        return (width, height, { x, y in snapshot[y * width + x] < 200 })
    }

    private func entries() -> [Entry] {
        (1...5).map { rosterEntry(Int64($0), number: $0, racer: "Racer \($0)") }
    }

    func testNoInkFallsOutsideTheLetterContentWidth() throws {
        let sheet = try ink(for: entries())
        var leftmost = sheet.width
        var rightmost = 0
        for y in 0..<sheet.height {
            for x in 0..<sheet.width where sheet.dark(x, y) {
                leftmost = min(leftmost, x)
                rightmost = max(rightmost, x)
            }
        }
        XCTAssertGreaterThanOrEqual(CGFloat(leftmost), content.minX - 1)
        XCTAssertLessThanOrEqual(CGFloat(rightmost), content.maxX + 1)
    }

    func testEachRowKeepsAWritableWeightLineAndHereBox() throws {
        let sheet = try ink(for: entries())
        var longestRun = 0
        var runs: [Int] = []
        for y in Int(content.minY)..<sheet.height - 48 {
            var run = 0
            var best = 0
            for x in 0..<sheet.width {
                if sheet.dark(x, y) {
                    run += 1
                    best = max(best, run)
                } else {
                    run = 0
                }
            }
            if best >= 14 { runs.append(best) }
            longestRun = max(longestRun, best)
        }
        XCTAssertGreaterThanOrEqual(longestRun, 504, "the header rule spans the content width")
        let lines = runs.filter { $0 >= 40 && $0 < 400 }
        XCTAssertGreaterThanOrEqual(lines.count, 5, "one weight line per racer")
        XCTAssertTrue(lines.allSatisfy { $0 >= 72 }, "a weight line is at least an inch: \(lines)")
    }
}
