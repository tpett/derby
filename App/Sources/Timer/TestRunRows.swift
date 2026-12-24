import DerbyEngine
import DerbyTimer

struct TestRunRow: Equatable, Identifiable {
    /// Nil for a sensor no lane reads from.
    var lane: Int?
    var sensor: Int?
    var timeText: String
    var place: Int?

    var id: String { lane.map { "lane-\($0)" } ?? "sensor-\(sensor ?? 0)" }
    var label: String { lane.map { "Lane \($0)" } ?? "Sensor \(sensor ?? 0) (no lane)" }
}

enum TestRunRows {
    static func make(
        results: [DerbyTimer.LaneResult], mapping: TimerLaneMapping, laneCount: Int
    ) -> [TestRunRow] {
        var bySensor: [Int: DerbyTimer.LaneResult] = [:]
        for result in results where bySensor[result.lane] == nil { bySensor[result.lane] = result }
        var rows: [TestRunRow] = []
        var shown: Set<Int> = []
        for lane in LaneRowOrder.lanes(laneCount: laneCount, reversed: false) {
            let sensor = mapping.sensor(forLane: lane)
            if let sensor { shown.insert(sensor) }
            let result = sensor.flatMap { bySensor[$0] }
            let text =
                sensor == nil ? "No sensor" : result.map(timeText) ?? "Waiting"
            rows.append(TestRunRow(lane: lane, sensor: sensor, timeText: text, place: result?.place))
        }
        for sensor in bySensor.keys.sorted() where !shown.contains(sensor) {
            let result = bySensor[sensor]!
            rows.append(
                TestRunRow(lane: nil, sensor: sensor, timeText: timeText(result), place: result.place))
        }
        return rows
    }

    private static func timeText(_ result: DerbyTimer.LaneResult) -> String {
        result.time.map { TimerTimeText.seconds(microseconds: $0) } ?? "No time"
    }
}
