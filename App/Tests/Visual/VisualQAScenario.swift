import DerbyCore
import DerbyEngine
import DerbyStore
import DerbyTimer
import Foundation

@testable import DerbyApp

final class StepClock: @unchecked Sendable {
    private let lock = NSLock()
    private var microseconds: Int64

    /// 2027-03-13 14:00 UTC, one second per call.
    static let defaultStart: Int64 = 1_804_946_400_000_000

    init(start: Int64 = StepClock.defaultStart) { microseconds = start }

    func next() -> Timestamp {
        lock.withLock {
            microseconds += 1_000_000
            return Timestamp(microsecondsSinceEpoch: microseconds)
        }
    }
}

private struct NoSerialPorts: SerialPortListing {
    func portNames(includeSystem: Bool) -> [String] { [] }
}

private final class MemoryRecents: RecentEventsStoring, @unchecked Sendable {
    var paths: [String]
    init(_ paths: [String] = []) { self.paths = paths }
    func load() -> [String] { paths }
    func save(_ paths: [String]) { self.paths = paths }
}

/// Times in ten-thousandths of a second. Cars are strictly ordered by roster id, except one pair
/// of cars in the same level that always run identical times and so tie for first in that level.
struct TimePlan {
    private var base: [EntryID: Int] = [:]
    private(set) var tiedPair: [EntryID] = []

    init(racing entries: [Entry]) {
        let racers = entries.filter(\.isActiveInLineup).sorted { $0.id.rawValue < $1.id.rawValue }
        for (index, entry) in racers.enumerated() { base[entry.id] = 30_000 + index * 37 }
        let official = racers.filter { $0.class == .official && $0.levelID != nil }
        let byLevel = Dictionary(grouping: official, by: \.levelID)
        if let pair = byLevel.values.sorted(by: { $0[0].id.rawValue < $1[0].id.rawValue })
            .first(where: { $0.count >= 2 })
        {
            tiedPair = Array(pair.prefix(2).map(\.id))
            for id in tiedPair { base[id] = 29_500 }
        }
    }

    func tenThousandths(_ entry: EntryID, lane: Int) -> Int { (base[entry] ?? 31_000) + lane * 3 }

    func text(_ entry: EntryID, lane: Int) -> String {
        let value = tenThousandths(entry, lane: lane)
        let fraction = String(value % 10_000)
        return "\(value / 10_000).\(String(repeating: "0", count: 4 - fraction.count))\(fraction)"
    }
}

struct VisualQANeeds: OptionSet {
    let rawValue: Int

    static let midRace = VisualQANeeds(rawValue: 1)
    static let finished = VisualQANeeds(rawValue: 2)
    static let welcome = VisualQANeeds(rawValue: 4)
}

/// The two rehearsal events, raced once per test process and then closed. Scenarios copy a closed
/// event folder into their own root and open that copy, so no test shares a live engine or a live database.
@MainActor
final class PreparedVisualEvents {
    let root: URL
    let midFolder: URL
    let finishedFolder: URL
    let audit: [AuditEntryRecord]

    private static var pending: Task<PreparedVisualEvents, Error>?
    private nonisolated static let rootPath = FileManager.default.temporaryDirectory
        .appendingPathComponent("derby-visual-qa-prepared-\(ProcessInfo.processInfo.processIdentifier)").path

    private init(root: URL, mid: URL, finished: URL, audit: [AuditEntryRecord]) {
        self.root = root
        midFolder = mid
        finishedFolder = finished
        self.audit = audit
    }

    static func shared() async throws -> PreparedVisualEvents {
        if pending == nil {
            atexit { try? FileManager.default.removeItem(atPath: PreparedVisualEvents.rootPath) }
            pending = Task { try await build() }
        }
        return try await pending!.value
    }

    private static func build() async throws -> PreparedVisualEvents {
        let root = URL(fileURLWithPath: rootPath, isDirectory: true)
        try? FileManager.default.removeItem(at: root)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let mid = root.appendingPathComponent("Rehearsal Derby.derby", isDirectory: true)
        let finished = root.appendingPathComponent("Finished Derby.derby", isDirectory: true)
        let audit = try await VisualQAScenario.prepare(mid) { engine in
            try VisualQAScenario.fill(engine)
            try VisualQAScenario.addBallots(engine)
            try await VisualQAScenario.accept(engine, through: 6)
        }
        try await VisualQAScenario.prepare(finished) { engine in
            try VisualQAScenario.fill(engine)
            try await VisualQAScenario.accept(engine, through: Int.max)
            try await VisualQAScenario.raceChampions(engine)
        }
        return PreparedVisualEvents(root: root, mid: mid, finished: finished, audit: audit)
    }
}

@MainActor
final class VisualQAScenario {
    let root: URL
    let needs: VisualQANeeds
    let audit: [AuditEntryRecord]
    private let midRaceSession: EventSession?
    private let finishedSession: EventSession?
    private let welcomeSession: EventSession?
    private let timer: StubTimer?

    private init(
        root: URL, needs: VisualQANeeds, audit: [AuditEntryRecord], mid: EventSession?, finished: EventSession?,
        welcome: EventSession?, timer: StubTimer?
    ) {
        self.root = root
        self.needs = needs
        self.audit = audit
        midRaceSession = mid
        finishedSession = finished
        welcomeSession = welcome
        self.timer = timer
    }

    var midRace: EventSession { requiring(midRaceSession, .midRace) }
    var finished: EventSession { requiring(finishedSession, .finished) }
    var empty: EventSession { requiring(welcomeSession, .welcome) }
    var stub: StubTimer { requiring(timer, .midRace) }
    var midEngine: RaceEngine { midRace.engine! }
    var finishedEngine: RaceEngine { finished.engine! }

    private func requiring<T>(_ value: T?, _ need: VisualQANeeds) -> T {
        guard let value else { preconditionFailure("this scenario was made without \(need)") }
        return value
    }

    func close() async {
        midRaceSession?.close()
        finishedSession?.close()
        await midRaceSession?.waitForRetirement()
        await finishedSession?.waitForRetirement()
        try? FileManager.default.removeItem(at: root)
    }

    static func with<R>(
        needs: VisualQANeeds = [.midRace, .finished, .welcome], _ body: (VisualQAScenario) async throws -> R
    ) async throws -> R {
        let scenario = try await make(needs: needs)
        do {
            let result = try await body(scenario)
            await scenario.close()
            return result
        } catch {
            await scenario.close()
            throw error
        }
    }

    private static func make(needs: VisualQANeeds) async throws -> VisualQAScenario {
        let prepared = try await PreparedVisualEvents.shared()
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("derby-visual-qa-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var mid: EventSession?
        var done: EventSession?
        do {
            var stub: StubTimer?
            if needs.contains(.midRace) {
                let folder = root.appendingPathComponent(prepared.midFolder.lastPathComponent, isDirectory: true)
                try FileManager.default.copyItem(at: prepared.midFolder, to: folder)
                let session = session(root: root, clock: reopenClock())
                mid = session
                try session.open(folder)
                stub = try await stageWithTimerResult(session.engine!, heatSequence: 7)
            }
            if needs.contains(.finished) {
                let folder = root.appendingPathComponent(prepared.finishedFolder.lastPathComponent, isDirectory: true)
                try FileManager.default.copyItem(at: prepared.finishedFolder, to: folder)
                let session = session(root: root, clock: reopenClock())
                done = session
                try session.open(folder)
            }
            let welcome =
                needs.contains(.welcome)
                ? session(
                    root: root,
                    recents: ["Spring Derby 2027", "Fall Practice"].map { "/Users/example/Derby/\($0).derby" },
                    clock: reopenClock())
                : nil
            return VisualQAScenario(
                root: root, needs: needs, audit: prepared.audit, mid: mid, finished: done, welcome: welcome,
                timer: stub)
        } catch {
            mid?.close()
            done?.close()
            await mid?.waitForRetirement()
            await done?.waitForRetirement()
            try? FileManager.default.removeItem(at: root)
            throw error
        }
    }

    private static func reopenClock() -> @Sendable () -> Timestamp {
        let clock = StepClock(start: StepClock.defaultStart + 86_400_000_000)
        return { clock.next() }
    }

    private static func session(
        root: URL, recents: [String] = [], clock: @escaping @Sendable () -> Timestamp
    ) -> EventSession {
        EventSession(
            recents: RecentEvents(storage: MemoryRecents(recents)), home: root,
            makeBackupTicker: { ManualTicker() },
            makeBackupCoordinator: { _, _, _ in RecordingBackups() },
            clock: clock, serialPorts: NoSerialPorts())
    }

    @discardableResult
    fileprivate static func prepare(
        _ folder: URL, _ body: (RaceEngine) async throws -> Void
    ) async throws -> [AuditEntryRecord] {
        let store = try EventStore.create(at: folder)
        let clock = StepClock()
        let engine = try RaceEngine(store: store, clock: { clock.next() })
        try await body(engine)
        let rows = try store.auditEntries()
        try store.moveWriteAheadLogIntoDatabase()
        try store.close()
        return rows
    }

    fileprivate static func fill(_ engine: RaceEngine) throws {
        try RehearsalEvent.fill(engine, seed: 2027)
        try engine.setWelcomeTimes(
            WelcomeTimes(checkin: "8:30 AM", racing: "10:00 AM", awards: "After lunch"))
        _ = try engine.buildSchedule(seed: 1)
    }

    fileprivate static func accept(_ engine: RaceEngine, through sequence: Int) async throws {
        let plan = TimePlan(racing: engine.snapshot.roster)
        let queued = engine.snapshot.schedule.heats
            .filter { $0.stage == .main && $0.status == .queued && $0.sequence <= sequence }
            .sorted { $0.sequence < $1.sequence }
        for heat in queued { try await acceptHeat(engine, heat, plan: plan) }
    }

    private static func acceptHeat(_ engine: RaceEngine, _ heat: ScheduledHeat, plan: TimePlan) async throws {
        _ = try await engine.stageHeat(heat.id)
        let typed = heat.lanes.enumerated().compactMap { index, id in
            id.map { TypedLaneResult(lane: index + 1, time: plan.text($0, lane: index + 1)) }
        }
        try engine.accept(heat: heat.id, typed: typed)
    }

    fileprivate static func raceChampions(_ engine: RaceEngine) async throws {
        let plan = TimePlan(racing: engine.snapshot.roster)
        switch try engine.buildChampionRace(seed: 3) {
        case .built: break
        case .needsConfirmation(let proposal): try engine.confirm(proposal)
        }
        let heats = engine.snapshot.schedule.heats
            .filter { $0.stage == .champion && $0.status == .queued }
            .sorted { $0.sequence < $1.sequence }
        for heat in heats.dropLast() { try await acceptHeat(engine, heat, plan: plan) }
    }

    fileprivate static func addBallots(_ engine: RaceEngine) throws {
        let judges = try (1...3).map { try engine.addJudge("Judge \($0)") }
        let levels = engine.snapshot.levels.filter(\.enabled).sorted { $0.sortOrder < $1.sortOrder }
        for (index, level) in levels.enumerated() {
            guard let levelID = level.id else { continue }
            let cars = engine.snapshot.roster.filter {
                $0.class == .official && $0.levelID == levelID && $0.bodyType == .wood && $0.isActiveInLineup
            }
            guard cars.count >= 3 else { continue }
            func key(_ award: DesignAward) -> AwardKey {
                AwardKey(award: award, level: .only(levelID), bodyType: .only(.wood))
            }
            func vote(_ award: DesignAward, _ picks: [Int?]) throws {
                for (judge, pick) in zip(judges, picks) {
                    if let pick { try engine.castVote(judge: judge, key: key(award), entry: cars[pick].id) }
                }
            }
            if index == 0 {
                try vote(.mostCreative, [0, 0, 1])
                try vote(.mostPatriotic, [2, 2, 2])
                try vote(.mostRealistic, [0, 2, 1])
                try vote(.mostTrailLifeLike, [1, nil, nil])
            } else {
                for (offset, award) in DesignAward.allCases.enumerated() {
                    try vote(award, [offset % 3, offset % 3, offset % 3])
                }
            }
        }
    }

    private static func stageWithTimerResult(_ engine: RaceEngine, heatSequence: Int) async throws -> StubTimer {
        let stub = StubTimer()
        try await engine.attachTimer(stub, scheduler: ManualScheduler())
        let heat = try mainHeat(engine, sequence: heatSequence)
        _ = try await engine.stageHeat(heat.id)
        try await engine.arm(heat: heat.id)
        await stub.emit(.raw(direction: .outbound, bytes: Data("RESET\r\nARM 1111\r\n".utf8)))
        await stub.emit(.raw(direction: .inbound, bytes: Data("READY\r\n".utf8)))
        await stub.emit(.gateOpened)
        let lanes = (1...4).map {
            DerbyTimer.LaneResult(lane: $0, time: 3_040_000 + $0 * 9_700, place: nil)
        }
        await stub.emit(.raw(direction: .inbound, bytes: Data("A=3.0497 B=3.0594 C=3.0691 D=3.0788\r\n".utf8)))
        await stub.emit(.result(lanes))
        try await BoundedWait.require("the timer result to become a pending run") {
            engine.snapshot.runs.contains { $0.heatID == heat.id && !$0.isAccepted }
        }
        await stub.emit(.result(lanes))
        try await BoundedWait.require("the duplicate result notice") { !engine.timerState.notices.isEmpty }
        return stub
    }

    private static func mainHeat(_ engine: RaceEngine, sequence: Int) throws -> ScheduledHeat {
        guard
            let heat = engine.snapshot.schedule.heats.first(where: {
                $0.stage == .main && $0.sequence == sequence
            })
        else { throw SnapshotError.missingHeat(sequence) }
        return heat
    }
}
