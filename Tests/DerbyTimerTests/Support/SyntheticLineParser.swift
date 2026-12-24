import Foundation

@testable import DerbyTimer

/// Invented line protocol for tests; not any real timer.
/// `HELLO <model>`, `GATE`, `RESULT 1=3.001 2=3.100 3=0.000 4=P2`, commands `RST`, `ARM 1,2`, `END`.
struct SyntheticLineParser: TimerParser {
    var lines = LineBuffer()
    var discardCount = 0
    let canForceEnd: Bool

    init(canForceEnd: Bool = true) { self.canForceEnd = canForceEnd }

    var resetCommand: Data? { Data("RST\r\n".utf8) }
    var forceEndCommand: Data? { canForceEnd ? Data("END\r\n".utf8) : nil }

    func armCommand(lanes: Set<Int>) -> Data? {
        Data("ARM \(lanes.sorted().map(String.init).joined(separator: ","))\r\n".utf8)
    }

    mutating func discardPartialInput() {
        discardCount += 1
        lines.clear()
    }

    mutating func consume(_ bytes: Data) -> [ParserEvent] {
        lines.append(bytes).compactMap { line in
            if line.hasPrefix("HELLO ") { return .model(String(line.dropFirst(6))) }
            if line == "GATE" { return .gateOpened }
            guard line.hasPrefix("RESULT ") else { return nil }
            let lanes = line.dropFirst(7).split(separator: " ").compactMap { field -> LaneResult? in
                let parts = field.split(separator: "=")
                guard parts.count == 2, let lane = Int(parts[0]) else { return nil }
                if parts[1].hasPrefix("P") {
                    return LaneResult(lane: lane, time: nil, place: Int(parts[1].dropFirst()))
                }
                guard let us = TimerTime.microseconds(fromSeconds: String(parts[1])) else {
                    return nil
                }
                return LaneResult(lane: lane, time: us, place: nil)
            }
            return .result(lanes)
        }
    }
}
