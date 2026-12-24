/// Tiered backup retention: the newest `recentCount` backups, then one per `fineInterval` within
/// `fineWindow` of now, then one per `coarseInterval` for anything older. Each bucket keeps its
/// oldest member, so a backup that survived thinning is never swapped for a later one.
public struct RetentionPolicy: Hashable, Sendable {
    public var recentCount: Int
    public var fineInterval: Int64
    public var fineWindow: Int64
    public var coarseInterval: Int64

    public static let standard = RetentionPolicy(
        recentCount: 10,
        fineInterval: 15 * 60 * 1_000_000,
        fineWindow: 12 * 60 * 60 * 1_000_000,
        coarseInterval: 60 * 60 * 1_000_000)

    public init(recentCount: Int, fineInterval: Int64, fineWindow: Int64, coarseInterval: Int64) {
        precondition(fineInterval > 0 && coarseInterval > 0, "intervals must be positive")
        self.recentCount = recentCount
        self.fineInterval = fineInterval
        self.fineWindow = fineWindow
        self.coarseInterval = coarseInterval
    }

    public func keep(_ timestamps: [Timestamp], now: Timestamp) -> Set<Timestamp> {
        let distinct = Set(timestamps).sorted()
        let recent = distinct.reversed().prefix(max(recentCount, 0))
        var kept = Set(recent)

        var seen = Set<Bucket>()
        for stamp in distinct where !kept.contains(stamp) {
            if seen.insert(bucket(of: stamp, now: now)).inserted { kept.insert(stamp) }
        }
        return kept
    }

    private struct Bucket: Hashable {
        var isFine: Bool
        var index: Int64
    }

    private func bucket(of stamp: Timestamp, now: Timestamp) -> Bucket {
        let micros = stamp.microsecondsSinceEpoch
        let (age, overflow) = now.microsecondsSinceEpoch.subtractingReportingOverflow(micros)
        let isFine = !overflow && age <= fineWindow
        let interval = isFine ? fineInterval : coarseInterval
        return Bucket(isFine: isFine, index: Self.floorDivide(micros, interval))
    }

    private static func floorDivide(_ value: Int64, _ divisor: Int64) -> Int64 {
        let quotient = value / divisor
        return value % divisor < 0 ? quotient - 1 : quotient
    }
}
