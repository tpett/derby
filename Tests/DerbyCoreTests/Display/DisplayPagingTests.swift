import Testing

@testable import DerbyCore

struct DisplayPagingTests {
    @Test(
        arguments: [
            (0, nil, 1), (1, nil, 1), (10, nil, 1), (11, nil, 2), (20, nil, 2), (21, nil, 3),
            (25, 10, 1), (25, 11, 2), (25, 100, 3), (25, 0, 1), (10, 5, 1),
        ] as [(Int, Int?, Int)])
    func pageCountCoversTheVisibleRows(rows: Int, topN: Int?, pages: Int) {
        #expect(DisplayPaging.pageCount(rows: rows, topN: topN) == pages)
    }

    @Test func visibleRowsAreCappedByTopNOnly() {
        #expect(DisplayPaging.visibleRows(rows: 25, topN: 10) == 10)
        #expect(DisplayPaging.visibleRows(rows: 5, topN: 10) == 5)
        #expect(DisplayPaging.visibleRows(rows: 25, topN: nil) == 25)
        #expect(DisplayPaging.visibleRows(rows: 25, topN: 0) == 0)
        #expect(DisplayPaging.visibleRows(rows: 25, topN: -3) == 0)
        #expect(DisplayPaging.visibleRows(rows: -4, topN: nil) == 0)
    }

    @Test func rowsPerPageAndPageSecondsMatchTheSpec() {
        #expect(DisplayPaging.rowsPerPage == 10)
        #expect(DisplayPaging.pageSeconds == 8)
    }

    @Test func hugeRowCountsDoNotOverflow() {
        #expect(DisplayPaging.pageCount(rows: Int.max, topN: nil) == Int.max / 10 + 1)
        #expect(DisplayPaging.pageCount(rows: Int.max - 1, topN: Int.max) == Int.max / 10 + 1)
    }
}
