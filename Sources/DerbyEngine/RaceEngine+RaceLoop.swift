import DerbyCore
import DerbyStore
import Foundation

public enum StageOutcome: Sendable, Equatable {
    case staged
    case stagedAndArmed
    /// The heat is staged; arming it did not work, and this says why.
    case stagedArmFailed(EngineError)
}

extension RaceEngine {
    /// With "Stage and arm in one step" on and a connected timer, arms the heat as well. Staging is
    /// kept when arming fails.
    @discardableResult
    public func stageHeat(_ id: Int) async throws -> StageOutcome {
        try applyTransition("stage-heat", .stage(heat: id), heat: id)
        publish(.staged)
        guard snapshot.settings.stageAndArm, case .connected = timerState.connection else {
            return .staged
        }
        do {
            try await arm(heat: id)
            return .stagedAndArmed
        } catch let error as EngineError {
            return .stagedArmFailed(error)
        }
    }

    public func unstage(heat id: Int) throws {
        try applyTransition("unstage-heat", .unstage(heat: id), heat: id)
        publish(.unstaged)
    }

    /// The timer is armed first; the heat becomes Armed in the same gated step, so a result the
    /// timer resends before arming finished is still discarded as arriving too early.
    public func arm(heat id: Int) async throws {
        try await armTimer(
            heat: Int64(id),
            beforeArming: {
                if try store.hasUnacceptedRuns(heat: Int64(id)) {
                    throw EngineError.pendingResultExists(heat: id)
                }
            },
            afterArmed: { try applyTransition("arm-heat", .arm(heat: id), heat: id, refusePending: true) })
    }

    public func disarm(heat id: Int) throws {
        try applyTransition("disarm-heat", .disarm(heat: id), heat: id)
    }

    public func abort(heat id: Int) throws {
        try applyTransition("abort-heat", .abort(heat: id), heat: id, clearPending: true)
    }

    public func discardPending(heat id: Int) throws {
        try applyTransition("discard-pending", .discardPending(heat: id), heat: id, clearPending: true)
    }

    /// Drops a typed result that was only saved for review. Unlike `discardPending`, it keeps no
    /// jumped rail in the car's count, and it refuses a result that came from the timer.
    public func discardDraft(heat id: Int) throws {
        try execute("discard-draft") { tx in
            guard try tx.heatRecord(id: Int64(id)) != nil else {
                throw EngineError.heatNotFound(Int64(id))
            }
            let saved = try tx.unacceptedRuns(heat: Int64(id))
            guard !saved.isEmpty else { throw EngineError.heatRefused(.noPendingResult) }
            guard saved.allSatisfy({ $0.source == .manual }) else {
                throw EngineError.pendingResultNotADraft(heat: id)
            }
            try Self.deleteUnacceptedRuns(heat: Int64(id), in: tx)
        }
    }

    /// Accepts the timer's saved result as recorded. Every car must have a time or an unfinished
    /// outcome; a blank lane has to be typed with `accept(heat:typed:)`.
    public func acceptPending(heat id: Int) throws {
        let group = try execute("accept-heat") { tx -> DisplayGroup in
            let step = try HeatTransition.reduce(.acceptPending(heat: id), heat: id, in: tx)
            let occupied = Dictionary(
                uniqueKeysWithValues: try tx.occupiedHeatLanes(heat: Int64(id)).map { ($0.lane, $0.entryID) })
            guard !occupied.isEmpty else { throw EngineError.emptyHeat }
            let runs = try tx.unacceptedRuns(heat: Int64(id))
            let latest = runs.map(\.attempt).max()
            let current = runs.filter { $0.attempt == latest && occupied[$0.lane] != nil }
            for lane in occupied.keys.sorted() {
                guard let run = current.first(where: { $0.lane == lane }) else {
                    throw EngineError.invalidLaneResult(lane: lane, .missingTime)
                }
                guard run.entryID == occupied[lane] else {
                    throw EngineError.invalidLaneResult(lane: lane, .stalePendingResult)
                }
                guard run.outcome != .finished || run.timeUs != nil else {
                    throw EngineError.invalidLaneResult(lane: lane, .missingTime)
                }
            }
            for run in runs where !current.contains(run) {
                try Self.deleteRun(run, note: "car-no-longer-in-lane", in: tx)
            }
            for run in current {
                var accepted = run
                accepted.acceptedAt = tx.at
                try tx.update(
                    accepted,
                    changes: [
                        FieldChange(
                            field: "accepted_at", old: nil, new: String(tx.at.microsecondsSinceEpoch))
                    ],
                    reason: nil)
            }
            try step.commitStatuses(in: tx)
            return DisplayGroup(heatGroupKey: step.target.groupKey)
        }
        accepted(group)
    }

    /// Accepts typed times, replacing any pending result. Allowed from Staged, Armed or Running.
    public func accept(heat id: Int, typed: [TypedLaneResult]) throws {
        let group = try execute("accept-heat") { tx -> DisplayGroup in
            guard let record = try tx.heatRecord(id: Int64(id)) else {
                throw EngineError.heatNotFound(Int64(id))
            }
            let occupied = Dictionary(
                uniqueKeysWithValues: try tx.occupiedHeatLanes(heat: Int64(id)).map { ($0.lane, $0.entryID) })
            let lanes = try TypedResultValidator.validate(
                typed, occupied: occupied, laneCount: try tx.settingsRecord().settings.laneCount)
            let step = try HeatTransition.reduce(.acceptTyped(heat: id, lanes: lanes), heat: id, in: tx)
            try Self.deleteUnacceptedRuns(heat: Int64(id), in: tx)
            let attempt = try tx.nextRunAttempt(heat: Int64(id))
            for lane in lanes {
                var run = RunRecord(
                    heatID: Int64(id), attempt: attempt, lane: lane.lane,
                    entryID: occupied[lane.lane]!, timeUs: lane.timeUs, outcome: lane.outcome,
                    source: .manual, acceptedAt: tx.at)
                try tx.insert(&run)
            }
            try step.commitStatuses(in: tx)
            return DisplayGroup(heatGroupKey: record.groupKey)
        }
        accepted(group)
    }

    public func saveTypedResult(heat id: Int, typed: [TypedLaneResult]) throws {
        try execute("save-typed-result") { tx in
            guard try tx.heatRecord(id: Int64(id)) != nil else {
                throw EngineError.heatNotFound(Int64(id))
            }
            let occupied = Dictionary(
                uniqueKeysWithValues: try tx.occupiedHeatLanes(heat: Int64(id)).map { ($0.lane, $0.entryID) })
            let lanes = try TypedResultValidator.validate(
                typed, occupied: occupied, laneCount: try tx.settingsRecord().settings.laneCount)
            _ = try HeatTransition.reduce(.saveTyped(heat: id, lanes: lanes), heat: id, in: tx)
            try Self.deleteUnacceptedRuns(heat: Int64(id), in: tx)
            let attempt = try tx.nextRunAttempt(heat: Int64(id))
            for lane in lanes {
                var run = RunRecord(
                    heatID: Int64(id), attempt: attempt, lane: lane.lane,
                    entryID: occupied[lane.lane]!, timeUs: lane.timeUs, outcome: lane.outcome,
                    source: .manual, acceptedAt: nil)
                try tx.insert(&run)
            }
        }
    }

    private func accepted(_ group: DisplayGroup) {
        publish(.accepted(raced: group))
        triggerBackup()
    }

    private func applyTransition(
        _ command: String, _ input: HeatInput, heat id: Int, clearPending: Bool = false,
        refusePending: Bool = false
    ) throws {
        try execute(command) { tx in
            let step = try HeatTransition.reduce(input, heat: id, in: tx)
            if refusePending, try !tx.unacceptedRuns(heat: Int64(id)).isEmpty {
                throw EngineError.pendingResultExists(heat: id)
            }
            if clearPending { try Self.discardPendingRuns(heat: Int64(id), in: tx) }
            try step.commitStatuses(in: tx)
        }
    }

    private func publish(_ event: DisplayEvent) {
        displayEvent = DisplayEventNotice(serial: (displayEvent?.serial ?? 0) + 1, event: event)
    }
}
