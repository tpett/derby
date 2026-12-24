/// Which timer sensor reports each track lane. Every sensor serves at most one lane.
public struct TimerLaneMapping: Hashable, Sendable {
    /// `sensors[lane - 1]` is the sensor for that lane.
    public private(set) var sensors: [Int]

    public init(laneCount: Int) {
        sensors = (0..<max(laneCount, 0)).map { $0 + 1 }
    }

    public init?(sensors: [Int]) {
        guard sensors.allSatisfy({ $0 >= 1 }), Set(sensors).count == sensors.count else { return nil }
        self.sensors = sensors
    }

    public var laneCount: Int { sensors.count }

    public func sensor(forLane lane: Int) -> Int? {
        sensors.indices.contains(lane - 1) ? sensors[lane - 1] : nil
    }

    public func lane(forSensor sensor: Int) -> Int? {
        sensors.firstIndex(of: sensor).map { $0 + 1 }
    }

    /// A sensor already serving another lane swaps places with this lane's sensor.
    public func assigning(sensor: Int, toLane lane: Int) -> TimerLaneMapping? {
        guard sensor >= 1, sensors.indices.contains(lane - 1) else { return nil }
        var next = self
        if let other = sensors.firstIndex(of: sensor) { next.sensors[other] = sensors[lane - 1] }
        next.sensors[lane - 1] = sensor
        return next
    }

    /// Extra lanes take the lowest sensors not already in use.
    public func resized(to laneCount: Int) -> TimerLaneMapping {
        var next = self
        if laneCount <= sensors.count {
            next.sensors = Array(sensors.prefix(max(laneCount, 0)))
            return next
        }
        var used = Set(sensors)
        var candidate = 1
        while next.sensors.count < laneCount {
            while used.contains(candidate) { candidate += 1 }
            next.sensors.append(candidate)
            used.insert(candidate)
        }
        return next
    }
}
