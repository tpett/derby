import Foundation

/// Reads the entries of one line left to right with no backtracking, so cost is linear in the line length.
struct ResultMatcher: Sendable {
    static let maximumEntries = 64
    static let maximumTimeCharacters = 20

    let entry: [TemplateElement]
    let separator: [TemplateElement]
    let laneLabels: LaneLabels
    let placeStyle: PlaceStyle
    let decimals: Int?
    let unit: TimeUnit
    let placeFromOrder: Bool
    let laneMap: LaneMap
    let noTimeAtOrAbove: Int?

    private struct Capture {
        var lane: Int?
        var time: Int?
        var place: Int?
    }

    func match(_ bytes: [UInt8], from start: Int) -> Result<[LaneResult], FrameFailure> {
        var end = bytes.count
        while end > start, Self.isSpace(bytes[end - 1]) { end -= 1 }
        var position = start
        while position < end, Self.isSpace(bytes[position]) { position += 1 }
        var lanes: [LaneResult] = []
        var seen = Set<Int>()
        while true {
            guard lanes.count < Self.maximumEntries else {
                return .failure(
                    FrameFailure(
                        column: position + 1, message: "A line can hold at most \(Self.maximumEntries) results."))
            }
            let entryStart = position
            var capture = Capture()
            if let failure = run(entry, bytes, &position, end, &capture, between: false) { return .failure(failure) }
            guard let timerLane = capture.lane, let rawTime = capture.time else { return .success(lanes) }
            guard seen.insert(timerLane).inserted else {
                return .failure(
                    FrameFailure(column: entryStart + 1, message: "Lane \(timerLane) appears twice in one line."))
            }
            guard let sensor = laneMap.sensor(forTimerLane: timerLane), sensor >= 1 else {
                return .failure(
                    FrameFailure(
                        column: entryStart + 1, message: "Timer lane \(timerLane) is outside the lane map."))
            }
            let time = noTimeAtOrAbove.map { rawTime >= $0 } == true ? nil : rawTime
            let place = capture.place ?? (placeFromOrder ? lanes.count + 1 : nil)
            lanes.append(LaneResult(lane: sensor, time: time, place: place))
            if position >= end { break }
            if let failure = run(separator, bytes, &position, end, &capture, between: true) { return .failure(failure) }
            if position >= end { break }
        }
        return .success(lanes)
    }

    private func run(
        _ elements: [TemplateElement], _ bytes: [UInt8], _ position: inout Int, _ end: Int,
        _ capture: inout Capture, between: Bool
    ) -> FrameFailure? {
        func fail(_ description: String, at index: Int? = nil) -> FrameFailure {
            FrameFailure(index ?? position, expected: description, in: bytes, end: end, between: between)
        }
        for element in elements {
            switch element {
            case .literal(let literal):
                for byte in literal {
                    guard position < end, bytes[position] == byte else {
                        return fail("`\(ByteEscapes.encode(literal))`")
                    }
                    position += 1
                }
            case .lane:
                guard let lane = readLane(bytes, &position, end) else { return fail(laneDescription) }
                capture.lane = lane
            case .time:
                let begin = position
                guard readTime(bytes, &position, end) else { return fail("a time such as 3.142", at: begin) }
                guard
                    let microseconds = TimerTime.microseconds(
                        fromDecimal: bytes[begin..<position], unit: unit)
                else {
                    return FrameFailure(column: begin + 1, message: "A time that large cannot be read.")
                }
                capture.time = microseconds
            case .place(let optional):
                if position < end, let place = placeValue(bytes[position]) {
                    capture.place = place
                    position += 1
                } else if !optional {
                    return fail("a place character")
                }
            case .whitespace(let optional):
                let begin = position
                while position < end, Self.isSpace(bytes[position]) { position += 1 }
                if !optional, position == begin { return fail("a space") }
            case .word(let optional):
                let begin = position
                while position < end, !Self.isSpace(bytes[position]) { position += 1 }
                if !optional, position == begin { return fail("text") }
            case .link:
                let begin = position
                while position < end, Self.isSpace(bytes[position]) { position += 1 }
                if position < end, bytes[position] == UInt8(ascii: "=") {
                    position += 1
                    while position < end, Self.isSpace(bytes[position]) { position += 1 }
                }
                if position == begin { return fail("`=` or a space") }
            }
        }
        return nil
    }

    private var laneDescription: String {
        switch laneLabels {
        case .numbers: "a lane number"
        case .upperLetters, .lowerLetters: "a lane letter"
        case .auto: "a lane number or letter"
        }
    }

    private func readLane(_ bytes: [UInt8], _ position: inout Int, _ end: Int) -> Int? {
        guard position < end else { return nil }
        let byte = bytes[position]
        func digits() -> Int? {
            var value = 0
            var count = 0
            while position < end, count < 3, Self.isDigit(bytes[position]) {
                value = value * 10 + Int(bytes[position] - UInt8(ascii: "0"))
                position += 1
                count += 1
            }
            return count > 0 ? value : nil
        }
        func letter(_ base: UInt8) -> Int? {
            guard byte >= base, byte < base + 26 else { return nil }
            position += 1
            return Int(byte - base) + 1
        }
        switch laneLabels {
        case .numbers: return digits()
        case .upperLetters: return letter(UInt8(ascii: "A"))
        case .lowerLetters: return letter(UInt8(ascii: "a"))
        case .auto:
            if Self.isDigit(byte) { return digits() }
            return letter(UInt8(ascii: "A")) ?? letter(UInt8(ascii: "a"))
        }
    }

    private func readTime(_ bytes: [UInt8], _ position: inout Int, _ end: Int) -> Bool {
        let begin = position
        let limit = min(end, begin + Self.maximumTimeCharacters)
        guard let decimals else {
            var sawDigit = false
            while position < limit, Self.isDigit(bytes[position]) || bytes[position] == UInt8(ascii: ".") {
                sawDigit = sawDigit || Self.isDigit(bytes[position])
                position += 1
            }
            return sawDigit
        }
        while position < limit, Self.isDigit(bytes[position]) { position += 1 }
        guard position > begin else { return false }
        guard decimals > 0 else { return true }
        guard position < limit, bytes[position] == UInt8(ascii: ".") else { return false }
        position += 1
        for _ in 0..<decimals {
            guard position < end, Self.isDigit(bytes[position]) else { return false }
            position += 1
        }
        return true
    }

    private func placeValue(_ byte: UInt8) -> Int? {
        func letter(_ base: UInt8) -> Int? { byte >= base && byte < base + 26 ? Int(byte - base) + 1 : nil }
        let symbol = byte >= 0x21 && byte <= 0x28 ? Int(byte - 0x20) : nil
        switch placeStyle {
        case .numbers: return byte >= UInt8(ascii: "1") && byte <= UInt8(ascii: "9") ? Int(byte - 0x30) : nil
        case .upperLetters: return letter(UInt8(ascii: "A"))
        case .lowerLetters: return letter(UInt8(ascii: "a"))
        case .bang: return symbol
        case .auto: return letter(UInt8(ascii: "A")) ?? letter(UInt8(ascii: "a")) ?? symbol
        }
    }

    static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || byte == 0x09 }
    static func isDigit(_ byte: UInt8) -> Bool { byte >= 0x30 && byte <= 0x39 }
}
