public enum DisplayPaging {
    public static let rowsPerPage = 10
    public static let pageSeconds = 8

    public static func visibleRows(rows: Int, topN: Int?) -> Int {
        let total = max(0, rows)
        guard let topN else { return total }
        return min(total, max(0, topN))
    }

    public static func pageCount(rows: Int, topN: Int?) -> Int {
        let visible = visibleRows(rows: rows, topN: topN)
        return max(1, visible / rowsPerPage + (visible % rowsPerPage == 0 ? 0 : 1))
    }
}
