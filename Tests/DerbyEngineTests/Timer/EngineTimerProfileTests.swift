import DerbyTimer
import Foundation
import Testing

@testable import DerbyEngine

private final class ScriptedLink: SerialLink, @unchecked Sendable {
    let events: AsyncStream<SerialLinkEvent>
    private let continuation: AsyncStream<SerialLinkEvent>.Continuation
    private let lock = NSLock()
    private var _sent: [Data] = []

    init() { (events, continuation) = AsyncStream.makeStream() }

    var sent: [String] { lock.withLock { _sent.map { String(decoding: $0, as: UTF8.self) } } }
    func inject(_ text: String) { continuation.yield(.received(Data(text.utf8))) }
    func open(settings: SerialSettings) { continuation.yield(.opened) }
    func close() { continuation.yield(.closed) }
    func send(_ data: Data) -> Bool {
        lock.withLock { _sent.append(data) }
        return true
    }
}

@MainActor
@Suite("EngineTimerProfile")
struct EngineTimerProfileTests {
    @Test func theSelectedProfilePersistsInTheTimerSettingsColumnAndIsAudited() async throws {
        try await withEngine { h in
            #expect(try h.engine.timerSettings().profile == nil)
            let before = try h.auditRows().count
            try h.engine.updateTimerSettings { $0.profile = BuiltInTimerProfiles.fastTrack }
            #expect(try h.engine.timerSettings().profile == BuiltInTimerProfiles.fastTrack)
            let rows = try h.auditRows().dropFirst(before)
            #expect(rows.map(\.field) == ["timer_settings"])
            #expect(rows.map(\.command) == ["update-timer-settings"])
        }
    }

    @Test func otherTimerEditsKeepTheProfileAndClearingItWorks() async throws {
        try await withEngine { h in
            try h.engine.updateTimerSettings { $0.profile = BuiltInTimerProfiles.dtx000 }
            try h.engine.assignTimerSensor(3, toLane: 1)
            try h.engine.updateTimerSettings { $0.resultTimeoutSeconds = 45 }
            #expect(try h.engine.timerSettings().profile == BuiltInTimerProfiles.dtx000)
            try h.engine.updateTimerSettings { $0.profile = nil }
            #expect(try h.engine.timerSettings().profile == nil)
            #expect(try h.engine.timerSettings().resultTimeoutSeconds == 45)
        }
    }

    @Test func anInvalidProfileIsRefusedAndWritesNothing() async throws {
        try await withEngine { h in
            var edited = BuiltInTimerProfiles.dtx000
            edited.serial.dataBits = 9
            let broken = edited
            let before = try h.auditRows().count
            #expect(throws: EngineError.invalidTimerSettings) {
                try h.engine.updateTimerSettings { $0.profile = broken }
            }
            #expect(try h.auditRows().count == before)
        }
    }

    @Test func settingsSavedBeforeProfilesExistStillLoad() async throws {
        try await withEngine { h in
            try h.engine.assignTimerSensor(3, toLane: 1)
            #expect(try h.engine.timerSettings().profile == nil)
        }
    }

    @Test func aProfileAdapterFeedsTheTestRunThroughTheUnchangedEngine() async throws {
        try await withEngine { h in
            let link = ScriptedLink()
            let adapter = try SerialTimerAdapter(link: link, profile: BuiltInTimerProfiles.champSmartLine)
            try await h.engine.attachTimer(adapter, scheduler: ManualScheduler())
            try await h.engine.startTestRun()
            #expect(link.sent == ["r\r", "om0\rom5\rom6\rom7\rom8\rrg\r"])
            link.inject("A=0.851c B=0.497b C=0.266a D=0.976d\r\n")
            await h.engine.drainTimerEvents()
            let shown = h.engine.timerState.testRunResults
            #expect(shown.map(\.lane) == [1, 2, 3, 4])
            #expect(shown.map(\.time) == [851_000, 497_000, 266_000, 976_000])
            await h.engine.detachTimer()
        }
    }

    @Test func anUnreadableLineBecomesABoundedNotice() async throws {
        try await withTimerRig { rig in
            let limit = TimerState.noticeLimit
            for index in 0..<(limit + 20) { rig.engine.handleTimerEvent(.unreadable("line \(index)")) }
            #expect(rig.engine.timerState.notices.count == limit)
            #expect(rig.warnings.last == .unreadableLine("line \(limit + 19)"))
            rig.engine.handleTimerEvent(.unreadable(String(repeating: "x", count: 5000)))
            #expect(rig.warnings.last == .unreadableLine(String(repeating: "x", count: 200)))
        }
    }
}
