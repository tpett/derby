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
}
