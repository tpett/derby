import Testing

@testable import DerbyStore

struct RetentionPolicyTests {
    let policy = RetentionPolicy.standard
    let now = at(100 * hour)

    func kept(_ stamps: [Timestamp], now: Timestamp? = nil) -> Set<Timestamp> {
        policy.keep(stamps, now: now ?? self.now)
    }

    @Test func standardPolicyMatchesTheSpec() {
        #expect(policy.recentCount == 10)
        #expect(policy.fineInterval == 15 * minute)
        #expect(policy.fineWindow == 12 * hour)
        #expect(policy.coarseInterval == hour)
    }

    @Test func emptyAndSingleInputs() {
        #expect(kept([]).isEmpty)
        #expect(kept([now]) == [now])
        #expect(kept([at(0)]) == [at(0)])
    }

    @Test func tenOrFewerAreAllKept() {
        let stamps = (0..<10).map { at(now.microsecondsSinceEpoch - Int64($0) * 10_000_000) }
        #expect(kept(stamps) == Set(stamps))
    }

    @Test func recentBackupsAreKeptNoMatterHowDense() {
        let stamps = (0..<30).map { at(now.microsecondsSinceEpoch - Int64($0) * 1_000_000) }
        #expect(kept(stamps) == Set(stamps.prefix(10)).union([stamps[29]]))
    }

    @Test func olderFineTierKeepsOnePerFifteenMinutes() {
        let recent = (0..<10).map { at(now.microsecondsSinceEpoch - Int64($0) * 1_000_000) }
        let base = now.microsecondsSinceEpoch - 90 * minute
        let aligned = base - base % (15 * minute)
        let bucketA = [aligned, aligned + 3 * minute, aligned + 14 * minute].map(at)
        let bucketB = [aligned + 15 * minute, aligned + 20 * minute].map(at)
        let result = kept(recent + bucketA + bucketB)
        #expect(result == Set(recent).union([at(aligned), at(aligned + 15 * minute)]))
    }

    @Test func beyondTheFineWindowKeepsOnePerHour() {
        let recent = (0..<10).map { at(now.microsecondsSinceEpoch - Int64($0) * 1_000_000) }
        let base = now.microsecondsSinceEpoch - 30 * hour
        let aligned = base - base % hour
        let older = [0, 15, 30, 45, 60, 75].map { at(aligned + Int64($0) * minute) }
        let result = kept(recent + older)
        #expect(result == Set(recent).union([at(aligned), at(aligned + hour)]))
    }

    @Test func fineWindowBoundaryIsInclusive() {
        let base = 50 * hour
        let atEdge = at(base + minute)
        let sameHourOlder = at(base)
        let edgeNow = at(atEdge.microsecondsSinceEpoch + policy.fineWindow)
        let recent = (0..<10).map { at(edgeNow.microsecondsSinceEpoch - Int64($0) * 1_000_000) }
        #expect(kept(recent + [atEdge, sameHourOlder], now: edgeNow) == Set(recent).union([atEdge, sameHourOlder]))

        let pastEdgeNow = at(edgeNow.microsecondsSinceEpoch + 1)
        let recent2 = (0..<10).map { at(pastEdgeNow.microsecondsSinceEpoch - Int64($0) * 1_000_000) }
        #expect(kept(recent2 + [atEdge, sameHourOlder], now: pastEdgeNow) == Set(recent2).union([sameHourOlder]))
    }

    @Test func twelveHourBoundaryKeepsTheFifteenMinuteTier() {
        let edgeNow = at(100 * hour)
        let edge = at(edgeNow.microsecondsSinceEpoch - 12 * hour)
        let sameQuarterLater = at(edge.microsecondsSinceEpoch + minute)
        let recent = (0..<10).map { at(edgeNow.microsecondsSinceEpoch - Int64($0) * 1_000_000) }
        let nextQuarter = at(edge.microsecondsSinceEpoch + 15 * minute)
        let result = kept(recent + [edge, sameQuarterLater, nextQuarter], now: edgeNow)
        #expect(result == Set(recent).union([edge, nextQuarter]))
    }

    @Test func justBeyondTwelveHoursThinsToHourly() {
        let edgeNow = at(100 * hour)
        let older = at(87 * hour + 10 * minute)
        let justBeyond = at(88 * hour - 1)
        let recent = (0..<10).map { at(edgeNow.microsecondsSinceEpoch - Int64($0) * 1_000_000) }
        #expect(kept(recent + [older, justBeyond], now: edgeNow) == Set(recent).union([older]))
    }

    @Test func sixHourEventWithABackupEveryFiveMinutes() {
        let start = 100 * hour
        let timeline = stride(from: 0, through: 360, by: 5).map { at(start + Int64($0) * minute) }
        let expectedMinutes =
            Array(stride(from: 0, through: 300, by: 15)) + Array(stride(from: 315, through: 360, by: 5))
        let expected = Set(expectedMinutes.map { at(start + Int64($0) * minute) })
        #expect(kept(timeline, now: at(start + 360 * minute)) == expected)
        #expect(expected.count == 31)
    }

    @Test func eventRunningSixHoursWithHeatBackupsOnlyAlsoThinsByTier() {
        let start = 100 * hour
        let timeline = stride(from: 0, through: 360, by: 1).map { at(start + Int64($0) * minute) }
        let result = kept(timeline, now: at(start + 360 * minute))
        let minutes = result.map { ($0.microsecondsSinceEpoch - start) / minute }.sorted()
        #expect(minutes == Array(stride(from: 0, through: 345, by: 15)) + Array(351...360))
    }

    @Test func inputOrderDoesNotMatter() {
        let stamps = (0..<80).map { at(now.microsecondsSinceEpoch - Int64($0) * 7 * minute) }
        #expect(kept(stamps) == kept(stamps.reversed()))
        #expect(kept(stamps) == kept(stamps.shuffledDeterministically()))
    }

    @Test func duplicatesCollapse() {
        let stamps = [now, now, at(now.microsecondsSinceEpoch - hour)]
        #expect(kept(stamps) == Set(stamps))
    }

    @Test func zeroRecentCountStillThinsByTier() {
        let thin = RetentionPolicy(
            recentCount: 0, fineInterval: 15 * minute, fineWindow: 2 * hour, coarseInterval: hour)
        let stamps = [at(now.microsecondsSinceEpoch - 1), at(now.microsecondsSinceEpoch - 2)]
        #expect(thin.keep(stamps, now: now).count == 1)
    }

    @Test func ancientAndFutureTimestampsDoNotOverflow() {
        let thin = RetentionPolicy(
            recentCount: 0, fineInterval: 15 * minute, fineWindow: 2 * hour, coarseInterval: hour)
        let extremes = [at(Int64.min), at(0), at(Int64.max - 1), at(Int64.max)]
        let expected: Set<Timestamp> = [at(Int64.min), at(0), at(Int64.max - 1)]
        #expect(thin.keep(extremes, now: at(Int64.max)) == expected)
        #expect(thin.keep(extremes, now: at(Int64.min)) == expected)
    }

    @Test func negativeTimestampsBucketByFloor() {
        let thin = RetentionPolicy(
            recentCount: 0, fineInterval: 15 * minute, fineWindow: Int64.max, coarseInterval: hour)
        let result = thin.keep([at(-1), at(-2), at(1)], now: at(0))
        #expect(result == [at(-2), at(1)])
    }
}

extension Array {
    func shuffledDeterministically() -> [Element] {
        enumerated().sorted { ($0.offset * 7919) % 101 < ($1.offset * 7919) % 101 }.map(\.element)
    }
}
