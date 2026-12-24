import Foundation

public enum ParserReplay {
    public static func run(log: String, parser: some TimerParser) throws -> [ParserEvent] {
        var parser = parser
        var events: [ParserEvent] = []
        for entry in try TimerLog.parse(log) {
            switch entry {
            case .event(_, let text) where TimerLog.isOpenedEvent(text):
                parser.discardPartialInput()
            case .bytes(_, .inbound, let data):
                events += parser.feed(data)
            default:
                break
            }
        }
        return events
    }
}
