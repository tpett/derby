public enum DisplayPaging {
    public static let rowsPerPage = 10
    public static let pageSeconds = 8

    public static func visibleRows(rows: Int, topN: Int?) -> Int {
        let total = max(0, rows)
        guard let topN else { return total }
        return min(total, max(0, topN))
    }

    /// Rows whose place is within the first `topN`, so cars tied inside the cut are never hidden.
    public static func visibleRows(places: [Int], topN: Int?) -> Int {
        guard let topN else { return places.count }
        return places.filter { $0 <= topN }.count
    }

    public static func pageCount(places: [Int], topN: Int?) -> Int {
        pageCount(rows: visibleRows(places: places, topN: topN), topN: nil)
    }

    public static func pageCount(rows: Int, topN: Int?) -> Int {
        let visible = visibleRows(rows: rows, topN: topN)
        return max(1, visible / rowsPerPage + (visible % rowsPerPage == 0 ? 0 : 1))
    }
}
