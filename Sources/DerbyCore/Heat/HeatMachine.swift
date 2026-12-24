extension HeatWarning: Error {}

public enum HeatMachine {
    public static func reduce(_ board: HeatBoard, _ input: HeatInput) -> (HeatBoard, [HeatWarning]) {
        var next = board
        do {
            try apply(input, to: &next)
            return (next, [])
        } catch let warning as HeatWarning {
            return (board, [warning])
        } catch {
            preconditionFailure("apply throws only HeatWarning")
        }
    }

    private static func apply(_ input: HeatInput, to board: inout HeatBoard) throws {
        switch input {
        case .stage(let id):
            let i = try index(id, board, from: [.queued])
            try requireNoRunningHeat(except: id, board)
            for j in board.heats.indices where board.heats[j].status == .staged {
                board.heats[j].status = .queued
            }
            board.heats[i].status = .staged
        case .unstage(let id):
            board.heats[try index(id, board, from: [.staged])].status = .queued
        case .arm(let id):
            let i = try index(id, board, from: [.staged])
            try requireNoRunningHeat(except: id, board)
            board.heats[i].status = .armed
        case .disarm(let id):
            board.heats[try index(id, board, from: [.armed])].status = .staged
        case .abort(let id):
            let i = try index(id, board, from: [.armed, .running])
            board.heats[i].status = .staged
            board.heats[i].pending = nil
        case .discardPending(let id):
            let i = try index(id, board, from: [.staged, .armed, .running])
            guard board.heats[i].pending != nil else { throw HeatWarning.noPendingResult }
            board.heats[i].pending = nil
        case .acceptPending(let id):
            let i = try index(id, board, from: [.staged, .armed, .running])
            guard board.heats[i].pending != nil else { throw HeatWarning.noPendingResult }
            board.heats[i].accept()
        case .acceptTyped(let id, _):
            board.heats[try index(id, board, from: [.staged, .armed, .running])].accept()
        case .saveTyped(let id, let lanes):
            let i = try index(id, board, from: [.staged, .armed, .running])
            board.heats[i].pending = PendingResult(source: .manual, lanes: lanes)
        case .void(let id):
            board.heats[try index(id, board, from: [.queued, .done])].status = .voided
        case .restore(let id):
            let i = try index(id, board, from: [.voided])
            board.heats[i].status = board.heats[i].hasAcceptedRuns ? .done : .queued
        case .timerGateOpened:
            if board.heats.contains(where: { $0.status == .running }) { return }
            guard let i = board.heats.firstIndex(where: { $0.status == .armed }) else {
                throw HeatWarning.gateIgnoredNotArmed
            }
            board.heats[i].status = .running
        case .timerResult(let lanes):
            guard let i = board.heats.firstIndex(where: { $0.status.isActive }) else {
                throw HeatWarning.resultIgnoredNotArmed
            }
            guard board.heats[i].status != .staged else { throw HeatWarning.resultDiscardedBeforeArmed }
            guard board.heats[i].pending == nil else { throw HeatWarning.duplicateResultKeptFirst }
            board.heats[i].pending = PendingResult(source: .timer, lanes: lanes)
        case .crashRestore:
            for i in board.heats.indices where [.armed, .running].contains(board.heats[i].status) {
                board.heats[i].status = .staged
            }
        }
    }

    private static func index(_ id: Int, _ board: HeatBoard, from allowed: Set<HeatStatus>) throws -> Int {
        guard let i = board.heats.firstIndex(where: { $0.id == id }) else {
            throw HeatWarning.unknownHeat(id)
        }
        guard allowed.contains(board.heats[i].status) else {
            throw HeatWarning.illegalTransition(from: board.heats[i].status)
        }
        return i
    }

    private static func requireNoRunningHeat(except id: Int, _ board: HeatBoard) throws {
        if let other = board.heats.first(where: { $0.id != id && [.armed, .running].contains($0.status) }) {
            throw HeatWarning.anotherHeatInProgress(other.id)
        }
    }
}

extension Heat {
    fileprivate mutating func accept() {
        status = .done
        pending = nil
        hasAcceptedRuns = true
    }
}
