import DerbyCore
import DerbyStore
import DerbyTimer
import Foundation

enum TimerResultOutcome: Sendable {
    case applied(heat: Int64, flags: [TimerWarning])
    case refused([TimerWarning])
}

enum TimerGateOutcome: Sendable {
    case opened(heat: Int64, timeoutSeconds: Int, settingsFault: Bool)
    case alreadyRunning
    case refused([TimerWarning])
}

extension RaceEngine {
    public static let reconnectDelaySeconds = 2

    public func attachTimer(
        _ adapter: any TimerAdapter, scheduler: any TimerScheduler = LiveTimerScheduler()
    ) async throws {
        let previous = timerSession
        let session = TimerSession(adapter: adapter, scheduler: scheduler)
        timerSession = session
        previous?.end()
        timerState = TimerState()
        timerState.supportsForceEnd = adapter.supportsForceEnd
        session.pump = Task { @MainActor [weak self, weak session] in
            var events = adapter.events.makeAsyncIterator()
            while true {
                session?.pumpWaiting = true
                let event = await events.next()
                session?.pumpWaiting = false
                guard let event, let self, let session else { break }
                if self.timerSession === session { self.handleTimerEvent(event) }
                session.eventHandled()
            }
            session?.pumpEnded = true
            if !Task.isCancelled, let self, let session { self.endTimerSession(session) }
        }
        if let previous { await previous.adapter.disconnect() }
        do {
            try await adapter.connect()
        } catch {
            guard timerSession === session else { throw EngineError.timerSessionEnded }
            endTimerSession(session)
            throw EngineError.timerCommandFailed(String(describing: error))
        }
        guard timerSession === session else { throw EngineError.timerSessionEnded }
        markTimerConnected()
    }

    public func detachTimer() async {
        guard let session = timerSession else { return }
        endTimerSession(session)
        await session.adapter.disconnect()
    }

    public func armTimer(heat heatID: Int64) async throws {
        try await armTimer(heat: heatID, beforeArming: {}, afterArmed: {})
    }

    func armTimer(
        heat heatID: Int64, beforeArming: () throws -> Void, afterArmed: () throws -> Void
    ) async throws {
        let session = try attachedTimer()
        try await session.gate.run {
            try requireCurrent(session)
            guard let heat = try store.heatRecord(id: heatID) else {
                throw EngineError.heatNotFound(heatID)
            }
            guard heat.status == .staged else { throw EngineError.heatNotArmable(heat.status) }
            armingHeat = heatID
            defer { armingHeat = nil }
            try beforeArming()
            let armed = try armingFingerprint(heat: heatID, reportingFaults: true)
            stopTestRun()
            try await resetAndArm(session, sensors: armed.sensors)
            await drainTimerEvents()
            try requireCurrent(session)
            guard try armingFingerprint(heat: heatID, reportingFaults: false) == armed else {
                throw EngineError.armingSuperseded(heat: heatID)
            }
            try afterArmed()
        }
    }

    private struct ArmingFingerprint: Equatable {
        var lanes: [HeatLaneRecord]
        var sensorByLane: [Int: Int]
        var sensors: Set<Int> { Set(sensorByLane.values) }
    }

    private func armingFingerprint(heat heatID: Int64, reportingFaults: Bool) throws -> ArmingFingerprint {
        let settings = reportingFaults ? effectiveTimerSettings() : (try? timerSettings()) ?? TimerSettings()
        let mapping = settings.laneMapping(laneCount: snapshot.settings.laneCount)
        let lanes = try store.occupiedHeatLanes(heat: heatID)
        return ArmingFingerprint(
            lanes: lanes,
            sensorByLane: Dictionary(
                uniqueKeysWithValues: lanes.compactMap { lane in
                    mapping.sensor(forLane: lane.lane).map { (lane.lane, $0) }
                }))
    }

    public func startTestRun() async throws {
        let session = try attachedTimer()
        try await session.gate.run {
            try requireCurrent(session)
            try requireNoHeatInPlay()
            try await resetAndArm(session, sensors: Set(currentLaneMapping().sensors))
            await drainTimerEvents()
            try requireCurrent(session)
            try requireNoHeatInPlay()
            timerState.testRunActive = true
            timerState.testRunResults = []
        }
    }

    public func stopTestRun() {
        timerState.testRunActive = false
        timerState.testRunResults = []
    }

    public func forceEndTimer() async throws {
        let session = try attachedTimer()
        try await session.gate.run {
            try requireCurrent(session)
            guard session.adapter.supportsForceEnd else { throw EngineError.forceEndUnavailable }
            guard try store.heatInPlay()?.status == .running else { throw EngineError.noRunningHeat }
            do {
                try await session.adapter.forceEnd()
            } catch {
                throw EngineError.timerCommandFailed(String(describing: error))
            }
        }
    }

    public func keepWaitingForResult() {
        guard let session = timerSession, let heat = timerState.noResultHeat else { return }
        timerState.noResultHeat = nil
        scheduleResultTimeout(session, heat: heat, seconds: resultTimeoutSeconds())
    }

    public func clearTimerNotices() {
        timerState.notices = []
    }

    public func timerSettings() throws -> TimerSettings {
        try TimerSettings.decode(store.loadEngineState().settings.timerSettings)
    }

    public func updateTimerSettings(_ edit: @Sendable (inout TimerSettings) -> Void) throws {
        try applyTimerSettings { settings, _ in
            var next = settings
            edit(&next)
            return next
        }
    }

    public func assignTimerSensor(_ sensor: Int, toLane lane: Int) throws {
        try applyTimerSettings { settings, laneCount in
            guard
                let mapping = settings.laneMapping(laneCount: laneCount)
                    .assigning(sensor: sensor, toLane: lane)
            else { throw EngineError.invalidTimerSettings }
            var next = settings
            next.sensors = mapping == TimerLaneMapping(laneCount: laneCount) ? nil : mapping.sensors
            return next
        }
    }

    private func applyTimerSettings(
        _ transform: @Sendable (TimerSettings, Int) throws -> TimerSettings
    ) throws {
        try execute("update-timer-settings") { tx in
            let record = try tx.settingsRecord()
            let old = try? TimerSettings.decode(record.timerSettings)
            let next = try transform(old ?? TimerSettings(), record.settings.laneCount)
            guard next.isValid else { throw EngineError.invalidTimerSettings }
            guard next != old else { return }
            var updated = record
            updated.timerSettings = next.encoded()
            try tx.update(
                updated,
                changes: [
                    FieldChange(field: "timer_settings", old: record.timerSettings, new: updated.timerSettings)
                ],
                reason: nil)
        }
    }

    /// True from when an arm, test run or force end takes the timer until it finishes.
    public var timerCommandInFlight: Bool { timerSession?.gate.isBusy ?? false }

    /// Best effort: waits for the pump to handle events already delivered to it, not ones the adapter has yet to deliver.
    var handledTimerEvents: Int { timerSession?.handledEvents ?? 0 }

    func waitForTimerEvents(handled count: Int) async {
        await timerSession?.waitForHandled(count)
    }

    func waitForTimerCommandWaiters(_ count: Int) async {
        await timerSession?.gate.waitForWaiters(count)
    }

    func drainTimerEvents() async {
        guard let session = timerSession else { return }
        var quiet = 0
        while quiet < 2, timerSession === session {
            let handled = session.handledEvents
            await withCheckedContinuation { resume in DispatchQueue.main.async { resume.resume() } }
            let idle = session.pumpWaiting || session.pumpEnded
            quiet = idle && session.handledEvents == handled ? quiet + 1 : 0
        }
    }

    static let unreadableLineLimit = 200

    func handleTimerEvent(_ event: TimerEvent) {
        guard let session = timerSession else { return }
        do {
            switch event {
            case .connected(let model):
                session.retry?.cancel()
                session.retry = nil
                timerState.connection = .connected(model: model)
            case .disconnected(let reason):
                timerState.connection = .disconnected(reason: reason)
                scheduleReconnect(session)
            case .gateOpened:
                if !timerState.testRunActive { try handleGateOpened(session) }
            case .result(let lanes):
                if timerState.testRunActive {
                    timerState.testRunResults = lanes
                } else {
                    try handleResult(lanes, session)
                }
            case .unreadable(let text):
                note(.unreadableLine(String(text.prefix(Self.unreadableLineLimit))))
            case .raw(let direction, let bytes):
                try store.appendTimerLog(
                    at: clock(), direction: direction == .inbound ? .rx : .tx, bytes: bytes)
            }
        } catch {
            note(.storeFailure(String(describing: error)))
        }
    }

    private func handleGateOpened(_ session: TimerSession) throws {
        let outcome = try execute("timer-gate-opened") { tx -> TimerGateOutcome in
            let settings = try tx.settingsRecord()
            let records = try tx.activeHeatRecords()
            let before = HeatBoard(heats: try records.map { try Self.heat($0, in: tx) })
            let (after, warnings) = HeatMachine.reduce(before, .timerGateOpened)
            guard warnings.isEmpty else { return .refused(warnings.map(TimerWarning.heat)) }
            guard
                let index = before.heats.indices.first(where: {
                    before.heats[$0].status != after.heats[$0].status
                })
            else { return .alreadyRunning }
            var opened = records[index]
            opened.status = .running
            try tx.update(
                opened,
                changes: [
                    FieldChange(
                        field: "status", old: records[index].status.rawValue, new: opened.status.rawValue)
                ],
                reason: nil)
            let stored = try? TimerSettings.decode(settings.timerSettings)
            return .opened(
                heat: opened.id!,
                timeoutSeconds: stored?.resultTimeoutSeconds ?? TimerSettings.defaultResultTimeoutSeconds,
                settingsFault: stored == nil)
        }
        switch outcome {
        case .opened(let heat, let seconds, let settingsFault):
            if settingsFault { note(.invalidTimerSettings) }
            scheduleResultTimeout(session, heat: heat, seconds: seconds)
        case .alreadyRunning: break
        case .refused(let warnings): warnings.forEach(note)
        }
    }

    private func handleResult(_ lanes: [DerbyTimer.LaneResult], _ session: TimerSession) throws {
        let outcome = try execute("timer-result") { tx -> TimerResultOutcome in
            let settings = try tx.settingsRecord()
            let stored = try? TimerSettings.decode(settings.timerSettings)
            let mapping = (stored ?? TimerSettings())
                .laneMapping(laneCount: settings.settings.laneCount)
            let records = try tx.activeHeatRecords()
            let target = records.first
            var cars: [Int: Int64] = [:]
            if let target {
                for car in try tx.occupiedHeatLanes(heat: target.id!) { cars[car.lane] = car.entryID }
            }
            let mapped = TimerResultMapper.map(lanes, mapping: mapping, cars: cars)
            let board = HeatBoard(heats: try records.map { try Self.heat($0, in: tx) })
            let reported = mapped.rows.map {
                DerbyCore.LaneResult(lane: $0.lane, timeUs: $0.timeUs, outcome: .finished)
            }
            let (_, warnings) = HeatMachine.reduce(board, .timerResult(lanes: reported))
            guard warnings.isEmpty, let target else { return .refused(warnings.map(TimerWarning.heat)) }
            let attempt = try tx.nextRunAttempt(heat: target.id!)
            for row in mapped.rows {
                var run = RunRecord(
                    heatID: target.id!, attempt: attempt, lane: row.lane, entryID: row.entryID,
                    timeUs: row.timeUs, outcome: .finished, source: .timer, acceptedAt: nil)
                try tx.insert(&run)
            }
            return .applied(
                heat: target.id!, flags: (stored == nil ? [.invalidTimerSettings] : []) + mapped.flags)
        }
        switch outcome {
        case .applied(_, let flags):
            session.timeout?.cancel()
            session.timeout = nil
            timerState.noResultHeat = nil
            flags.forEach(note)
        case .refused(let warnings):
            warnings.forEach(note)
        }
    }

    nonisolated static func heat(_ record: HeatRecord, in tx: AuditTransaction) throws -> Heat {
        let runs = try tx.unacceptedRuns(heat: record.id!)
        let pending = runs.first.map { first in
            PendingResult(
                source: first.source,
                lanes: runs.map {
                    DerbyCore.LaneResult(lane: $0.lane, timeUs: $0.timeUs, outcome: $0.outcome)
                })
        }
        return Heat(
            id: Int(record.id!), stage: record.stage, kind: record.kind, sequence: record.sequence,
            counts: record.counts, status: record.status, pending: pending,
            hasAcceptedRuns: try tx.hasAcceptedRuns(heat: record.id!))
    }

    private func scheduleResultTimeout(_ session: TimerSession, heat: Int64, seconds: Int) {
        session.timeout?.cancel()
        session.timeout = session.scheduler.schedule(afterSeconds: seconds) { [weak self, weak session] in
            guard let self, let session, self.timerSession === session else { return }
            session.timeout = nil
            do {
                guard try self.store.heatRecord(id: heat)?.status == .running,
                    !(try self.store.hasUnacceptedRuns(heat: heat))
                else { return }
                self.timerState.noResultHeat = heat
            } catch {
                self.note(.storeFailure(String(describing: error)))
            }
        }
    }

    private func resultTimeoutSeconds() -> Int {
        effectiveTimerSettings().resultTimeoutSeconds
    }

    private func scheduleReconnect(_ session: TimerSession) {
        session.retry?.cancel()
        session.retryGeneration += 1
        let generation = session.retryGeneration
        session.retry = session.scheduler.schedule(afterSeconds: Self.reconnectDelaySeconds) {
            [weak self, weak session] in
            guard let adapter = session?.adapter, self?.timerSession === session else { return }
            var failed = false
            do { try await adapter.connect() } catch { failed = true }
            guard let self, let session, self.timerSession === session else { return }
            if failed {
                self.scheduleReconnect(session)
            } else if session.retryGeneration == generation {
                session.retry = nil
                self.markTimerConnected()
            }
        }
    }

    /// Some drivers report a connection only by `connect()` returning.
    private func markTimerConnected() {
        switch timerState.connection {
        case .detached, .disconnected: timerState.connection = .connected(model: nil)
        case .connected: break
        }
    }

    private func endTimerSession(_ session: TimerSession) {
        guard timerSession === session else { return }
        timerSession = nil
        session.end()
        timerState = TimerState()
    }

    private func requireCurrent(_ session: TimerSession) throws {
        guard timerSession === session else { throw EngineError.timerSessionEnded }
    }

    private func requireNoHeatInPlay() throws {
        if let inPlay = try store.heatInPlay() { throw EngineError.testRunBlocked(heat: inPlay.id ?? 0) }
    }

    private func attachedTimer() throws -> TimerSession {
        guard let session = timerSession else { throw EngineError.timerNotAttached }
        return session
    }

    private func currentLaneMapping() -> TimerLaneMapping {
        effectiveTimerSettings().laneMapping(laneCount: snapshot.settings.laneCount)
    }

    private func effectiveTimerSettings() -> TimerSettings {
        do {
            return try timerSettings()
        } catch EngineError.invalidTimerSettings {
            note(.invalidTimerSettings)
        } catch {
            note(.storeFailure(String(describing: error)))
        }
        return TimerSettings()
    }

    private func resetAndArm(_ session: TimerSession, sensors: Set<Int>) async throws {
        do {
            try Task.checkCancellation()
            try await session.adapter.reset()
            try Task.checkCancellation()
            try await session.adapter.arm(lanes: sensors)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw EngineError.timerCommandFailed(String(describing: error))
        }
    }

    private func note(_ warning: TimerWarning) {
        timerState.notices.append(TimerNotice(at: clock(), warning: warning))
        if timerState.notices.count > TimerState.noticeLimit {
            timerState.notices.removeFirst(timerState.notices.count - TimerState.noticeLimit)
        }
    }
}
