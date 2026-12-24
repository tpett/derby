import DerbyStore
import XCTest

@testable import DerbyApp

@MainActor
final class AuditLogModelTests: XCTestCase {
    private func entry(_ id: Int64, group: String, at: Int64) -> AuditEntryRecord {
        AuditEntryRecord(
            id: id, at: Timestamp(microsecondsSinceEpoch: at), command: "EditRun", groupID: group,
            entity: "run", entityID: 1, field: "time_us", old: "1", new: "2", reason: nil)
    }

    func testStartsEmptyAndNotLoaded() {
        let model = AuditLogModel(provider: InMemoryAuditProvider(entries: []))
        XCTAssertEqual(model.groups, [])
        XCTAssertEqual(model.state, .idle)
    }

    func testLoadGroupsEntriesFromProvider() async {
        let provider = InMemoryAuditProvider(entries: [
            entry(1, group: "a", at: 1), entry(2, group: "b", at: 2), entry(3, group: "b", at: 2),
        ])
        let model = AuditLogModel(provider: provider, formatting: .standard(timeZone: .gmt))
        await model.load()
        XCTAssertEqual(model.state, .loaded)
        XCTAssertEqual(model.groups.map(\.id), ["b", "a"])
    }

    func testLoadOfEmptyLogIsLoadedWithNoGroups() async {
        let model = AuditLogModel(provider: InMemoryAuditProvider(entries: []))
        await model.load()
        XCTAssertEqual(model.state, .loaded)
        XCTAssertTrue(model.groups.isEmpty)
    }

    func testReloadPicksUpNewEntries() async {
        let provider = InMemoryAuditProvider(entries: [entry(1, group: "a", at: 1)])
        let model = AuditLogModel(provider: provider)
        await model.load()
        provider.append(entry(2, group: "b", at: 2))
        await model.load()
        XCTAssertEqual(model.groups.map(\.id), ["b", "a"])
    }

    func testProviderFailureIsReportedAndKeepsPreviousGroups() async {
        let provider = InMemoryAuditProvider(entries: [entry(1, group: "a", at: 1)])
        let model = AuditLogModel(provider: provider)
        await model.load()
        provider.setFailing(true)
        await model.load()
        XCTAssertEqual(model.state, .failed)
        XCTAssertEqual(model.groups.map(\.id), ["a"])
    }
}
