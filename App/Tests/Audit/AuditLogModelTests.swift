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

private final class GatedProvider: AuditEntryProviding, @unchecked Sendable {
    typealias Continuation = CheckedContinuation<[AuditEntryRecord], Error>

    private let lock = NSLock()
    private var pending: [Int: Continuation] = [:]
    private var requestCount = 0
    private var cancelled: Set<Int> = []
    private let honorsCancellation: Bool
    private let arrivals: AsyncStream<Int>
    private let arrivalSink: AsyncStream<Int>.Continuation
    private var arrivalIterator: AsyncStream<Int>.AsyncIterator

    init(honorsCancellation: Bool) {
        self.honorsCancellation = honorsCancellation
        let (stream, sink) = AsyncStream<Int>.makeStream()
        arrivals = stream
        arrivalSink = sink
        arrivalIterator = stream.makeAsyncIterator()
    }

    func auditEntries() async throws -> [AuditEntryRecord] {
        let index = lock.withLock {
            defer { requestCount += 1 }
            return requestCount
        }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: Continuation) in
                lock.withLock { pending[index] = continuation }
                arrivalSink.yield(index)
            }
        } onCancel: {
            lock.withLock { _ = cancelled.insert(index) }
            if honorsCancellation { resolve(index, .failure(CancellationError())) }
        }
    }

    func nextArrival() async {
        _ = await arrivalIterator.next()
    }

    func wasCancelled(_ index: Int) -> Bool {
        lock.withLock { cancelled.contains(index) }
    }

    func resolve(_ index: Int, _ result: Result<[AuditEntryRecord], Error>) {
        let continuation = lock.withLock { pending.removeValue(forKey: index) }
        continuation?.resume(with: result)
    }
}

private struct Boom: Error {}

@MainActor
final class AuditLogOverlappingLoadTests: XCTestCase {
    private func entry(_ id: Int64, group: String) -> AuditEntryRecord {
        AuditEntryRecord(
            id: id, at: Timestamp(microsecondsSinceEpoch: id), command: "EditRun", groupID: group,
            entity: "run", entityID: 1, field: "time_us", old: "1", new: "2", reason: nil)
    }

    private func startTwoLoads(
        _ provider: GatedProvider, _ model: AuditLogModel
    ) async -> (Task<Void, Never>, Task<Void, Never>) {
        let first = Task { await model.load() }
        await provider.nextArrival()
        let second = Task { await model.load() }
        await provider.nextArrival()
        return (first, second)
    }

    func testSlowEarlierSuccessDoesNotOverwriteNewerSuccess() async {
        let provider = GatedProvider(honorsCancellation: false)
        let model = AuditLogModel(provider: provider)
        let (first, second) = await startTwoLoads(provider, model)
        provider.resolve(1, .success([entry(2, group: "new")]))
        await second.value
        provider.resolve(0, .success([entry(1, group: "old")]))
        await first.value
        XCTAssertEqual(model.groups.map(\.id), ["new"])
        XCTAssertEqual(model.state, .loaded)
    }

    func testLateEarlierFailureDoesNotReplaceNewerSuccess() async {
        let provider = GatedProvider(honorsCancellation: false)
        let model = AuditLogModel(provider: provider)
        let (first, second) = await startTwoLoads(provider, model)
        provider.resolve(1, .success([entry(2, group: "new")]))
        await second.value
        provider.resolve(0, .failure(Boom()))
        await first.value
        XCTAssertEqual(model.state, .loaded)
        XCTAssertEqual(model.groups.map(\.id), ["new"])
    }

    func testLateEarlierSuccessDoesNotHideNewerFailure() async {
        let provider = GatedProvider(honorsCancellation: false)
        let model = AuditLogModel(provider: provider)
        let (first, second) = await startTwoLoads(provider, model)
        provider.resolve(1, .failure(Boom()))
        await second.value
        provider.resolve(0, .success([entry(1, group: "old")]))
        await first.value
        XCTAssertEqual(model.state, .failed)
        XCTAssertEqual(model.groups, [])
    }

    func testEarlierResultArrivingFirstIsReplacedByNewer() async {
        let provider = GatedProvider(honorsCancellation: false)
        let model = AuditLogModel(provider: provider)
        let (first, second) = await startTwoLoads(provider, model)
        provider.resolve(0, .success([entry(1, group: "old")]))
        await first.value
        XCTAssertEqual(model.state, .loading)
        XCTAssertTrue(model.groups.isEmpty)
        provider.resolve(1, .success([entry(2, group: "new")]))
        await second.value
        XCTAssertEqual(model.groups.map(\.id), ["new"])
        XCTAssertEqual(model.state, .loaded)
    }

    func testCancelledLoadPublishesNothingAndIsNotAFailure() async {
        let provider = GatedProvider(honorsCancellation: true)
        let model = AuditLogModel(provider: provider)
        let load = Task { await model.load() }
        await provider.nextArrival()
        load.cancel()
        await load.value
        XCTAssertEqual(model.state, .idle)
        XCTAssertEqual(model.groups, [])
    }

    func testCancelledLoadIgnoresDataThatArrivesAnyway() async {
        let provider = GatedProvider(honorsCancellation: false)
        let model = AuditLogModel(provider: provider)
        let load = Task { await model.load() }
        await provider.nextArrival()
        load.cancel()
        provider.resolve(0, .success([entry(1, group: "late")]))
        await load.value
        XCTAssertEqual(model.groups, [])
        XCTAssertEqual(model.state, .idle)
    }

    func testCancelledReloadKeepsPreviousGroupsAndLoadedState() async {
        let provider = GatedProvider(honorsCancellation: true)
        let model = AuditLogModel(provider: provider)
        let first = Task { await model.load() }
        await provider.nextArrival()
        provider.resolve(0, .success([entry(1, group: "kept")]))
        await first.value
        let reload = Task { await model.load() }
        await provider.nextArrival()
        reload.cancel()
        await reload.value
        XCTAssertEqual(model.state, .loaded)
        XCTAssertEqual(model.groups.map(\.id), ["kept"])
    }

    func testStartingANewLoadCancelsTheEarlierOne() async {
        let provider = GatedProvider(honorsCancellation: true)
        let model = AuditLogModel(provider: provider)
        let (first, second) = await startTwoLoads(provider, model)
        XCTAssertTrue(provider.wasCancelled(0))
        XCTAssertFalse(provider.wasCancelled(1))
        provider.resolve(1, .success([entry(2, group: "new")]))
        await first.value
        await second.value
        XCTAssertEqual(model.groups.map(\.id), ["new"])
        XCTAssertEqual(model.state, .loaded)
    }

    func testRefreshFailureIsFlaggedOnlyWhenGroupsAreAlreadyShown() async {
        let provider = InMemoryAuditProvider(entries: [])
        let model = AuditLogModel(provider: provider)
        provider.setFailing(true)
        await model.load()
        XCTAssertFalse(model.showsRefreshFailure)
        provider.setFailing(false)
        provider.append(entry(1, group: "a"))
        await model.load()
        provider.setFailing(true)
        await model.load()
        XCTAssertTrue(model.showsRefreshFailure)
        provider.setFailing(false)
        await model.load()
        XCTAssertFalse(model.showsRefreshFailure)
    }
}
