import DerbyCore
import DerbyStore
import DerbyTimer
import Foundation

enum TimerResultOutcome: Sendable {
    case applied(heat: Int64, flags: [TimerWarning])
    case refused([TimerWarning])
}

enum TimerGateOutcome: Sendable {
    case opened(heat: Int64, timeoutSeconds: Int)
    case alreadyRunning
    case refused([TimerWarning])
}

extension RaceEngine {
    public static let reconnectDelaySeconds = 2

    /// Connects `adapter` and starts handling its events on the main actor.
    public func attachTimer(
        _ adapter: any TimerAdapter, scheduler: any TimerScheduler = LiveTimerScheduler()
    ) async throws {
        await detachTimer()
        let session = TimerSession(adapter: adapter, scheduler: scheduler)
        timerSession = session
        timerState.supportsForceEnd = adapter.supportsForceEnd
        session.pump = Task { [weak self] in
            for await event in adapter.events { self?.handleTimerEvent(event) }
        }
        do {
            try await adapter.connect()
        } catch {
            session.pump?.cancel()
            timerSession = nil
            timerState = TimerState()
            throw EngineError.timerCommandFailed(String(describing: error))
        }
        markTimerConnected()
    }

    public func detachTimer() async {
        guard let session = timerSession else { return }
        timerSession = nil
        session.pump?.cancel()
        session.cancelScheduled()
        timerState = TimerState()
        await session.adapter.disconnect()
    }

    /// Resets the timer, then arms the sensors of the heat's occupied lanes. It never changes the heat.
    ///
    /// Call it while the heat is still Staged and move the heat to Armed afterwards, so a stale result
    /// the timer resends on reset is judged against a heat that is not yet armed.
    public func armTimer(heat heatID: Int64) async throws {
        let session = try attachedTimer()
        guard let heat = try store.heatRecord(id: heatID) else { throw EngineError.heatNotFound(heatID) }
        guard heat.status == .staged || heat.status == .armed else {
            throw EngineError.heatNotArmable(heat.status)
        }
        let mapping = try currentLaneMapping()
        let sensors = Set(
            try store.heatLaneRecords(heat: heatID).compactMap { mapping.sensor(forLane: $0.lane) })
        stopTestRun()
        try await resetAndArm(session, sensors: sensors)
    }

    /// Arms every mapped sensor with no heat; results show in `timerState.testRunResults` and are saved nowhere.
    public func startTestRun() async throws {
        let session = try attachedTimer()
        if let inPlay = try store.heatInPlay() {
            throw EngineError.testRunBlocked(heat: inPlay.id ?? 0)
        }
        try await resetAndArm(session, sensors: Set(currentLaneMapping().sensors))
        timerState.testRunActive = true
        timerState.testRunResults = []
    }

    public func stopTestRun() {
        timerState.testRunActive = false
        timerState.testRunResults = []
    }

    public func forceEndTimer() async throws {
        let session = try attachedTimer()
        guard session.adapter.supportsForceEnd else { throw EngineError.forceEndUnavailable }
        guard try store.heatInPlay()?.status == .running else { throw EngineError.noRunningHeat }
        do {
            try await session.adapter.forceEnd()
        } catch {
            throw EngineError.timerCommandFailed(String(describing: error))
        }
    }

    /// The operator chose to keep waiting after the no-result offer.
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

    /// Choosing a sensor already serving another lane swaps the two.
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
            let old = try TimerSettings.decode(record.timerSettings)
            let next = try transform(old, record.settings.laneCount)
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

    /// Waits until the adapter's event stream has ended and every event in it has been handled.
    func timerPumpFinished() async {
        await timerSession?.pump?.value
    }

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
            return .opened(
                heat: opened.id!,
                timeoutSeconds: try TimerSettings.decode(settings.timerSettings).resultTimeoutSeconds)
        }
        switch outcome {
        case .opened(let heat, let seconds): scheduleResultTimeout(session, heat: heat, seconds: seconds)
        case .alreadyRunning: break
        case .refused(let warnings): warnings.forEach(note)
        }
    }

    private func handleResult(_ lanes: [DerbyTimer.LaneResult], _ session: TimerSession) throws {
        let outcome = try execute("timer-result") { tx -> TimerResultOutcome in
            let settings = try tx.settingsRecord()
            let mapping = try TimerSettings.decode(settings.timerSettings)
                .laneMapping(laneCount: settings.settings.laneCount)
            let records = try tx.activeHeatRecords()
            let target = records.first
            var cars: [Int: Int64] = [:]
            if let target {
                for car in try tx.heatLaneRecords(heat: target.id!) { cars[car.lane] = car.entryID }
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
            return .applied(heat: target.id!, flags: mapped.flags)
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

    private nonisolated static func heat(_ record: HeatRecord, in tx: AuditTransaction) throws -> Heat {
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
            counts: record.counts, status: record.status, pending: pending)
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
        do {
            return try timerSettings().resultTimeoutSeconds
        } catch {
            note(.storeFailure(String(describing: error)))
            return TimerSettings.defaultResultTimeoutSeconds
        }
    }

    private func scheduleReconnect(_ session: TimerSession) {
        session.retry?.cancel()
        session.retry = session.scheduler.schedule(afterSeconds: Self.reconnectDelaySeconds) {
            [weak self, weak session] in
            guard let self, let session, self.timerSession === session else { return }
            session.retry = nil
            do {
                try await session.adapter.connect()
                guard self.timerSession === session else { return }
                self.markTimerConnected()
            } catch {
                guard self.timerSession === session else { return }
                self.scheduleReconnect(session)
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

    private func attachedTimer() throws -> TimerSession {
        guard let session = timerSession else { throw EngineError.timerNotAttached }
        return session
    }

    private func currentLaneMapping() throws -> TimerLaneMapping {
        try timerSettings().laneMapping(laneCount: snapshot.settings.laneCount)
    }

    private func resetAndArm(_ session: TimerSession, sensors: Set<Int>) async throws {
        do {
            try await session.adapter.reset()
            try await session.adapter.arm(lanes: sensors)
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
