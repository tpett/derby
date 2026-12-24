import Foundation

public enum ParserReplay {
    /// Feeds each inbound entry of a recorded log to `parser` in order, with the no-time rule applied.
    public static func run(log: String, parser: some TimerParser) throws -> [ParserEvent] {
        var parser = parser
        parser.discardPartialInput()
        var events: [ParserEvent] = []
        for entry in try TimerLog.parse(log) {
            guard case .bytes(_, .inbound, let data) = entry else { continue }
            events += parser.feed(data)
        }
        return events
    }
}
