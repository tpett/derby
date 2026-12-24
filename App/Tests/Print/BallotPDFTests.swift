import DerbyCore
import PDFKit
import XCTest

@testable import DerbyApp

@MainActor
final class BallotPDFTests: XCTestCase {
    private func document(
        _ roster: [Entry], judges: Int, title: String = "Pack 12 Derby"
    ) throws -> PDFDocument {
        let pages = ballotPages(roster, judges: judges, title: title)
        return try XCTUnwrap(PDFDocument(data: BallotPDF.data(for: pages)))
    }

    private func text(_ document: PDFDocument, page: Int) -> String {
        (document.page(at: page)?.string ?? "").replacingOccurrences(of: "\n", with: " ")
    }

    private func cars(_ count: Int) -> [Entry] {
        (0..<count).map { ballotCar(Int64($0 + 1), number: $0 + 1) }
    }

    func testPDFPageCountIsJudgesTimesGroupsTimesCarPages() throws {
        let size = BallotPaginator.carsPerPage
        for judges in 2...4 {
            for (count, carPages) in [(1, 1), (size + 1, 2)] {
                let roster = cars(count) + [ballotCar(900, number: 90, level: 2)]
                XCTAssertEqual(
                    try document(roster, judges: judges).pageCount, judges * (carPages + 1))
            }
        }
    }

    func testEveryPageShowsTitleJudgeGroupAwardsAndPageNumber() throws {
        let size = BallotPaginator.carsPerPage
        let doc = try document(cars(size + 1), judges: 2)
        XCTAssertEqual(doc.pageCount, 4)
        for index in 0..<4 {
            let page = text(doc, page: index)
            XCTAssertTrue(page.contains("PACK 12 DERBY"), page)
            XCTAssertTrue(page.contains("Judge \(index / 2 + 1)"), page)
            XCTAssertTrue(page.contains("Foxes, Wood Block"), page)
            for award in ["Most Creative", "Most Patriotic", "Most Realistic", "Most Trail Life-Like"] {
                XCTAssertTrue(page.uppercased().contains(award.uppercased()), "\(award): \(page)")
            }
            XCTAssertTrue(page.contains("Page \(index + 1) of 4"), page)
        }
    }

    func testCarsLandOnTheirOwnPageAndUnnumberedCarsPrint() throws {
        let size = BallotPaginator.carsPerPage
        var roster = cars(size)
        roster.append(ballotCar(500, number: nil))
        let doc = try document(roster, judges: 1)
        XCTAssertTrue(text(doc, page: 0).contains("Racer 1"))
        XCTAssertFalse(text(doc, page: 0).contains("Racer 500"))
        XCTAssertTrue(text(doc, page: 1).contains("Racer 500"))
    }

    func testThePageHasNoImagesSoNoLogoCanPrint() throws {
        let doc = try document(cars(3), judges: 1)
        let page = try XCTUnwrap(doc.page(at: 0)?.pageRef)
        var resources: CGPDFDictionaryRef?
        var xObjects: CGPDFDictionaryRef?
        if let dictionary = page.dictionary,
            CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources), let resources
        {
            XCTAssertFalse(CGPDFDictionaryGetDictionary(resources, "XObject", &xObjects))
        }
    }

    func testEveryGlyphIsSetInOpenSans() throws {
        let doc = try document(cars(3), judges: 1)
        let attributed = try XCTUnwrap(doc.page(at: 0)?.attributedString)
        var names = Set<String>()
        attributed.enumerateAttribute(.font, in: NSRange(location: 0, length: attributed.length)) {
            value, _, _ in
            if let font = value as? NSFont { names.insert(font.fontName) }
        }
        XCTAssertFalse(names.isEmpty)
        XCTAssertTrue(names.allSatisfy { $0.contains("OpenSans") }, "\(names)")
    }

    func testALongNameIsTruncatedAndEveryCarKeepsItsRow() throws {
        let long = String(repeating: "Wolfgang", count: 30)
        var roster = cars(BallotPaginator.carsPerPage)
        roster[0] = ballotCar(1, number: 1)
        roster[0].racerName = long
        let doc = try document(roster, judges: 1)
        XCTAssertEqual(doc.pageCount, 1)
        let page = text(doc, page: 0)
        XCTAssertFalse(page.contains(long))
        XCTAssertTrue(page.contains("Racer \(BallotPaginator.carsPerPage)"))
        XCTAssertTrue(page.contains("Page 1 of 1"))
    }
}
