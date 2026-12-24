import Foundation

/// How the timer's own lane labels become sensor numbers: reverse within the lane count, then shift.
public struct LaneMap: Hashable, Sendable, Codable {
    public var reversed: Bool
    public var laneCount: Int
    public var offset: Int

    public init(reversed: Bool = false, laneCount: Int = 4, offset: Int = 0) {
        self.reversed = reversed
        self.laneCount = laneCount
        self.offset = offset
    }

    private enum CodingKeys: String, CodingKey { case reversed, laneCount, offset }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        reversed = try values.value(.reversed, default: false)
        laneCount = try values.value(.laneCount, default: 4)
        offset = try values.value(.offset, default: 0)
    }

    public func sensor(forTimerLane lane: Int) -> Int? {
        var value = lane
        if reversed {
            guard (1...max(laneCount, 1)).contains(lane) else { return nil }
            let (top, topOverflow) = laneCount.addingReportingOverflow(1)
            guard !topOverflow else { return nil }
            let (flipped, overflow) = top.subtractingReportingOverflow(lane)
            guard !overflow else { return nil }
            value = flipped
        }
        let (sum, overflow) = value.addingReportingOverflow(offset)
        return overflow ? nil : sum
    }

    public func timerLane(forSensor sensor: Int) -> Int? {
        let (lane, overflow) = sensor.subtractingReportingOverflow(offset)
        guard !overflow else { return nil }
        guard reversed else { return lane }
        let (top, topOverflow) = laneCount.addingReportingOverflow(1)
        guard !topOverflow else { return nil }
        let (flipped, flippedOverflow) = top.subtractingReportingOverflow(lane)
        return flippedOverflow ? nil : flipped
    }
}
