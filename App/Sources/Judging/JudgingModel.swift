import DerbyCore
import DerbyEngine
import Observation

@MainActor
@Observable
final class JudgingModel {
    struct Message: Equatable {
        var text: String
        var isError: Bool
    }

    let engine: RaceEngine
    var newJudgeName = ""
    private(set) var message: Message?
    private(set) var pendingRemoval: JudgeRemovalProposal?
    private var requestedLevel: AwardScope<LevelID>?
    private var requestedBody: AwardScope<BodyType>?

    init(engine: RaceEngine) {
        self.engine = engine
    }

    var board: JudgingBoard { JudgingBoard(engine.snapshot) }

    private var selection: (level: AwardScope<LevelID>, body: AwardScope<BodyType>)? {
        board.resolve(level: requestedLevel, body: requestedBody)
    }

    var selectedLevel: AwardScope<LevelID>? { selection?.level }
    var selectedBody: AwardScope<BodyType>? { selection?.body }

    var group: JudgingBoard.Group? {
        selection.flatMap { board.group(level: $0.level, body: $0.body) }
    }

    var ballotBlocker: String? {
        let judging = engine.snapshot.judging
        return BallotPaginator.blocker(judges: judging.judges, report: judging.report)
    }

    var ballotPages: [BallotPage] { BallotPaginator.pages(engine: engine) }

    var addJudgeBlocker: String? {
        newJudgeName.allSatisfy(\.isWhitespace) ? "Enter the judge's name." : nil
    }

    var removalPrompt: String? {
        pendingRemoval.map {
            "Remove \($0.judge.name)? Their \($0.voteCount) \($0.voteCount == 1 ? "vote" : "votes") will be deleted."
        }
    }

    func selectLevel(_ scope: AwardScope<LevelID>) { requestedLevel = scope }
    func selectBody(_ scope: AwardScope<BodyType>) { requestedBody = scope }

    func addJudge() {
        run {
            try engine.addJudge(newJudgeName)
            newJudgeName = ""
        }
    }

    func removeJudge(_ id: JudgeID) {
        run {
            if case .needsConfirmation(let proposal) = try engine.removeJudge(id) {
                pendingRemoval = proposal
            }
        }
    }

    func confirmRemoval() {
        guard let proposal = pendingRemoval else { return }
        pendingRemoval = nil
        run { try engine.confirm(proposal) }
    }

    func cancelRemoval() { pendingRemoval = nil }

    func vote(judge: JudgeID, key: AwardKey, entry: EntryID?) {
        run {
            if let entry {
                try engine.castVote(judge: judge, key: key, entry: entry)
            } else {
                try engine.clearVote(judge: judge, key: key)
            }
        }
    }

    func rule(key: AwardKey, entry: EntryID) { run { try engine.setRuling(key: key, entry: entry) } }

    func recordWinner(key: AwardKey, entry: EntryID) {
        run { try engine.recordWinner(key: key, entry: entry) }
    }

    func clearRuling(key: AwardKey) { run { try engine.clearRuling(key: key) } }

    func clear(_ flag: JudgingBoard.Flag) {
        switch flag.kind {
        case .vote(let judge, let key): run { try engine.clearVote(judge: judge, key: key) }
        case .ruling(let key): run { try engine.clearRuling(key: key) }
        }
    }

    private func run(_ body: () throws -> Void) {
        message = nil
        do {
            try body()
        } catch EngineError.staleProposal {
            message = Message(
                text: "This judge's votes changed. Remove the judge again.", isError: true)
        } catch let error as EngineError {
            message = Message(
                text: SettingsMessages.message(for: error, levelName: nil), isError: true)
        } catch {
            message = Message(
                text: "Something went wrong: \(error.localizedDescription)", isError: true)
        }
    }
}
