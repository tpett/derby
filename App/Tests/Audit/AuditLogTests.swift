import DerbyStore
import XCTest

@testable import DerbyApp

final class AuditLogTests: XCTestCase {
    private func entry(
        _ id: Int64?, group: String, at micros: Int64, command: String = "EditRun",
        entity: String = "run", entityID: Int64? = 1, field: String? = "time_us",
        old: String? = "100", new: String? = "200", reason: String? = nil
    ) -> AuditEntryRecord {
        AuditEntryRecord(
            id: id, at: Timestamp(microsecondsSinceEpoch: micros), command: command, groupID: group,
            entity: entity, entityID: entityID, field: field, old: old, new: new, reason: reason)
    }

    private let format = AuditFormatting(timestamp: { "T\($0.microsecondsSinceEpoch)" })

    private func groups(_ entries: [AuditEntryRecord]) -> [AuditGroup] {
        AuditLog.groups(from: entries, formatting: format)
    }

    func testEmptyLogHasNoGroups() {
        XCTAssertEqual(groups([]), [])
    }

    func testRowsSharingGroupIDFormOneGroup() {
        let result = groups([
            entry(1, group: "a", at: 10, field: "time_us"),
            entry(2, group: "a", at: 10, field: "lane"),
            entry(3, group: "b", at: 20),
        ])
        XCTAssertEqual(result.map(\.id), ["b", "a"])
        XCTAssertEqual(result[1].rows.map(\.field), ["time_us", "lane"])
    }

    func testSingleEntryIsOneGroup() {
        let result = groups([entry(1, group: "a", at: 10)])
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].rows.count, 1)
    }

    func testGroupsAreNewestFirst() {
        let result = groups([
            entry(1, group: "old", at: 10), entry(2, group: "new", at: 30),
            entry(3, group: "mid", at: 20),
        ])
        XCTAssertEqual(result.map(\.id), ["new", "mid", "old"])
    }

    func testEqualTimestampsOrderByLaterWrittenFirst() {
        let result = groups([
            entry(1, group: "first", at: 10), entry(2, group: "second", at: 10),
            entry(3, group: "third", at: 10),
        ])
        XCTAssertEqual(result.map(\.id), ["third", "second", "first"])
    }

    func testOrderingIsIndependentOfInputOrder() {
        let entries = [
            entry(1, group: "a", at: 10, field: "x"), entry(2, group: "a", at: 10, field: "y"),
            entry(3, group: "b", at: 10), entry(4, group: "c", at: 5),
            entry(nil, group: "d", at: 10), entry(nil, group: "e", at: 10),
        ]
        let expected = groups(entries)
        XCTAssertEqual(groups(entries.reversed()), expected)
        XCTAssertEqual(groups(entries.shuffledDeterministically()), expected)
    }

    func testRowsWithoutIDsOrderDeterministicallyWithinAGroup() {
        let rows = [
            entry(nil, group: "a", at: 1, field: "b"), entry(nil, group: "a", at: 1, field: "a"),
        ]
        XCTAssertEqual(groups(rows)[0].rows.map(\.field), ["a", "b"])
        XCTAssertEqual(groups(rows.reversed())[0].rows.map(\.field), ["a", "b"])
    }

    func testRowOrderIsTotalAcrossNilAndMaxIDsAndReasonOnlyDifferences() {
        let rows = [
            entry(Int64.max, group: "a", at: 1, reason: "x"), entry(nil, group: "a", at: 1, reason: "x"),
            entry(5, group: "a", at: 1, reason: "b"), entry(5, group: "a", at: 1, reason: "a"),
            entry(5, group: "a", at: 1, reason: nil),
            entry(6, group: "a", at: 1, field: nil, old: nil, new: nil),
            entry(6, group: "a", at: 1, field: "", old: nil, new: nil),
            entry(7, group: "a", at: 1, old: nil, new: "n"), entry(7, group: "a", at: 1, old: "", new: "n"),
        ]
        let expected = groups(rows)[0].rows
        XCTAssertEqual(groups(rows.reversed())[0].rows, expected)
        XCTAssertEqual(groups(rows.shuffledDeterministically())[0].rows, expected)
        XCTAssertNil(expected[0].id)
        XCTAssertEqual(expected.last?.id, Int64.max)
        XCTAssertEqual(expected.filter { $0.id == 5 }.map(\.reason), [nil, "a", "b"])
    }

    func testGroupTakesLatestRowTimestamp() {
        let result = groups([
            entry(1, group: "a", at: 10), entry(2, group: "a", at: 12), entry(3, group: "b", at: 11),
        ])
        XCTAssertEqual(result.map(\.id), ["a", "b"])
        XCTAssertEqual(result[0].timestamp, "T12")
    }

    func testSummaryNamesCommandAndFieldCount() {
        let one = groups([entry(1, group: "a", at: 1)])[0]
        XCTAssertEqual(one.summary, "EditRun: 1 field changed")
        let two = groups([entry(1, group: "a", at: 1), entry(2, group: "a", at: 1, field: "lane")])[0]
        XCTAssertEqual(two.summary, "EditRun: 2 fields changed")
    }

    func testSummaryCountsCreatedOrRemovedRecordsSeparately() {
        let created = groups([entry(1, group: "a", at: 1, command: "AddCar", field: nil, old: nil, new: nil)])[0]
        XCTAssertEqual(created.summary, "AddCar: 1 record added or removed")
        let mixed = groups([
            entry(1, group: "a", at: 1, command: "Fix"),
            entry(2, group: "a", at: 1, command: "Fix", entity: "heat", field: nil, old: nil, new: nil),
            entry(3, group: "a", at: 1, command: "Fix", entity: "heat", field: nil, old: nil, new: nil),
        ])[0]
        XCTAssertEqual(mixed.summary, "Fix: 1 field changed, 2 records added or removed")
    }

    func testGroupCommandComesFromItsRows() {
        XCTAssertEqual(groups([entry(1, group: "a", at: 1, command: "Reorder")])[0].command, "Reorder")
    }

    func testRowShowsEntityFieldOldNewAndMissingValues() {
        let row = groups([entry(1, group: "a", at: 1, entityID: 7, old: nil, new: "9", reason: "typo")])[0].rows[0]
        XCTAssertEqual(row.target, "run #7")
        XCTAssertEqual(row.field, "time_us")
        XCTAssertEqual(row.old, "—")
        XCTAssertEqual(row.new, "9")
        XCTAssertEqual(row.reason, "typo")
    }

    func testRowWithoutEntityIDOrFieldHasPlainTarget() {
        let row = groups([entry(1, group: "a", at: 1, entityID: nil, field: nil, old: nil, new: nil)])[0].rows[0]
        XCTAssertEqual(row.target, "run")
        XCTAssertNil(row.field)
    }

    func testEmptyValueIsShownDistinctFromMissing() {
        let row = groups([entry(1, group: "a", at: 1, old: "", new: nil)])[0].rows[0]
        XCTAssertEqual(row.old, "(empty)")
        XCTAssertEqual(row.new, "—")
    }

    func testStandardFormattingIsDeterministicForAZoneAndLocale() {
        let utc = AuditFormatting.standard(timeZone: TimeZone(secondsFromGMT: 0)!)
        let micros: Int64 = 1_700_000_000_123_456
        XCTAssertEqual(utc.timestamp(Timestamp(microsecondsSinceEpoch: micros)), "2023-11-14 22:13:20")
        let east = AuditFormatting.standard(timeZone: TimeZone(secondsFromGMT: 3600)!)
        XCTAssertEqual(east.timestamp(Timestamp(microsecondsSinceEpoch: micros)), "2023-11-14 23:13:20")
    }

    func testTenThousandEntriesGroupQuickly() {
        let entries = (0..<10_000).map { i in
            entry(Int64(i), group: "g\(i / 3)", at: Int64(i / 3), field: "f\(i % 3)")
        }
        let start = ContinuousClock.now
        let result = AuditLog.groups(from: entries, formatting: .standard(timeZone: .gmt))
        let elapsed = ContinuousClock.now - start
        XCTAssertEqual(result.count, 3334)
        XCTAssertEqual(result.first?.id, "g3333")
        XCTAssertLessThan(elapsed, .seconds(5))
    }
}

extension Array {
    fileprivate func shuffledDeterministically() -> [Element] {
        enumerated().sorted { ($0.offset * 7919) % 13 < ($1.offset * 7919) % 13 }.map(\.element)
    }
}
