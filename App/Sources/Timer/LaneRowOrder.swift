enum LaneRowOrder {
    static func lanes(laneCount: Int, reversed: Bool) -> [Int] {
        let lanes = Array(stride(from: 1, through: max(laneCount, 0), by: 1))
        return reversed ? lanes.reversed() : lanes
    }

    static func preview(laneCount: Int, reversed: Bool) -> String {
        let lanes = lanes(laneCount: laneCount, reversed: reversed)
        guard !lanes.isEmpty else { return "Now Racing lists no lanes." }
        return "Now Racing lists lanes \(lanes.map(String.init).joined(separator: ", "))."
    }
}
