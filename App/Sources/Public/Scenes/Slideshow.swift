import DerbyCore

struct Slideshow: Equatable {
    static let secondsPerSlide = 6

    private let entries: [EntryID]
    private let seed: UInt64

    init(entries: [EntryID], seed: UInt64) {
        self.entries = Array(Set(entries)).sorted()
        self.seed = seed
    }

    static func slide(atElapsedSeconds seconds: Int) -> Int {
        max(0, seconds) / secondsPerSlide
    }

    func entry(atSlide slide: Int) -> EntryID? {
        guard !entries.isEmpty else { return nil }
        let pass = max(0, slide) / entries.count
        return order(pass: pass)[max(0, slide) % entries.count]
    }

    private func order(pass: Int) -> [EntryID] {
        guard entries.count > 2 else { return shuffled(pass: 0) }
        var current = shuffled(pass: pass)
        if pass > 0, current[0] == shuffled(pass: pass - 1)[entries.count - 1] {
            current.swapAt(0, 1)
        }
        return current
    }

    private func shuffled(pass: Int) -> [EntryID] {
        var generator = SplitMix64(state: seed &+ UInt64(pass) &* 0x9E37_79B9_7F4A_7C15)
        var result = entries
        guard result.count > 1 else { return result }
        for index in stride(from: result.count - 1, to: 0, by: -1) {
            result.swapAt(index, Int(generator.next() % UInt64(index + 1)))
        }
        return result
    }
}

private struct SplitMix64 {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
