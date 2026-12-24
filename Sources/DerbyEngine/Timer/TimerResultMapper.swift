import DerbyTimer

enum TimerResultMapper {
    struct Row: Equatable, Sendable {
        var lane: Int
        var entryID: Int64
        /// Nil when the timer gave no time for a lane that holds a car.
        var timeUs: Int?
    }

    struct Mapped: Equatable, Sendable {
        var rows: [Row]
        var flags: [TimerWarning]
    }

    /// `cars` maps each occupied track lane to its entry. A time for an empty lane or an unmapped
    /// sensor becomes a flag and no row. The first reading of a repeated sensor wins.
    static func map(
        _ results: [DerbyTimer.LaneResult], mapping: TimerLaneMapping, cars: [Int: Int64]
    ) -> Mapped {
        var times: [Int: Int?] = [:]
        for result in results where times[result.lane] == nil {
            times[result.lane] = result.time.flatMap { $0 >= 0 ? $0 : nil }
        }
        var flags: [TimerWarning] = []
        for sensor in times.keys.sorted() {
            guard let time = times[sensor] ?? nil else { continue }
            guard let lane = mapping.lane(forSensor: sensor) else {
                flags.append(.unmappedSensor(sensor))
                continue
            }
            if cars[lane] == nil { flags.append(.timeInEmptyLane(lane: lane, timeUs: time)) }
        }
        let rows = cars.keys.sorted().map { lane in
            let time = mapping.sensor(forLane: lane).flatMap { times[$0] ?? nil }
            return Row(lane: lane, entryID: cars[lane]!, timeUs: time)
        }
        return Mapped(rows: rows, flags: flags)
    }
}
