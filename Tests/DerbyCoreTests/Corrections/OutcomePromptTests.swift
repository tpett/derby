import Testing

@testable import DerbyCore

private let jumpedFirst: [LaneResult] = result(.jumpedRail, .finished, .finished, .finished)

@Suite struct CorrectionOutcomePromptTests {
    @Test(arguments: [HeatStatus.armed, .running])
    func firstJumpedRailBeforeAcceptancePromptsToAbortTheHeat(status: HeatStatus) throws {
        let prompts = try Corrections.prompts(
            for: lineup(heat: 4, status: status), result: jumpedFirst, history: [], sequence: 8)
        #expect(prompts == [RunPrompt(lane: 1, entry: carA, action: .rerunHeat(.abort(heatID: 4)))])
    }

    @Test func firstJumpedRailOnAStagedTypedResultPromptsToDiscardIt() throws {
        let prompts = try Corrections.prompts(
            for: lineup(heat: 4, status: .staged), result: jumpedFirst, history: [], sequence: 8)
        #expect(
            prompts == [RunPrompt(lane: 1, entry: carA, action: .rerunHeat(.discardPending(heatID: 4)))])
    }

    @Test(arguments: [HeatStage.main, .runoff], [true, false])
    func firstJumpedRailAfterAcceptancePromptsForOneOffWithSameStageAndCounts(
        stage: HeatStage, counts: Bool
    ) throws {
        let source = lineup(status: .done, stage: stage, counts: counts)
        let prompts = try Corrections.prompts(for: source, result: jumpedFirst, history: [], sequence: 8)
        let expected = PlannedHeat(
            groupKey: "level-1", stage: stage, kind: .oneOff, sequence: 8, counts: counts,
            lanes: [carA, carB, carC, carD])
        #expect(prompts == [RunPrompt(lane: 1, entry: carA, action: .rerunHeat(.oneOff(expected)))])
    }

    @Test func secondJumpedRailRemovesTheCarAndRerunsTheOthersInTheSameLanes() throws {
        let history = [acceptedRun(heat: 3, lane: 2, entry: carB, us: nil, outcome: .jumpedRail)]
        let source = lineup(status: .done, stage: .champion, counts: false)
        let prompts = try Corrections.prompts(
            for: source, result: result(.finished, .jumpedRail, .finished, .finished), history: history,
            sequence: 8)
        let others = PlannedHeat(
            groupKey: "level-1", stage: .champion, kind: .oneOff, sequence: 8, counts: false,
            lanes: [carA, nil, carC, carD])
        #expect(
            prompts == [
                RunPrompt(
                    lane: 2, entry: carB,
                    action: .removeCarAndRerunOthers(remove: carB, rerun: others))
            ])
    }

    @Test(arguments: [HeatStatus.staged, .armed, .running, .done])
    func secondJumpedRailInAnyReviewableHeatBuildsAOneOffForTheOthers(
        status: HeatStatus
    ) throws {
        let history = [
            Run(
                heatID: 1, attempt: 1, lane: 1, entryID: carA, timeUs: nil, outcome: .jumpedRail,
                acceptedAt: nil)
        ]
        let prompts = try Corrections.prompts(
            for: lineup(heat: 1, status: status, stage: .runoff, counts: false), result: jumpedFirst,
            history: history, sequence: 8)
        let others = PlannedHeat(
            groupKey: "level-1", stage: .runoff, kind: .oneOff, sequence: 8, counts: false,
            lanes: [nil, carB, carC, carD])
        #expect(
            prompts == [
                RunPrompt(
                    lane: 1, entry: carA,
                    action: .removeCarAndRerunOthers(remove: carA, rerun: others))
            ])
    }

    @Test func thirdJumpedRailStillRemovesTheCar() throws {
        let history = (1...2).map {
            acceptedRun(heat: $0 + 10, lane: 1, entry: carA, us: nil, outcome: .jumpedRail)
        }
        let prompts = try Corrections.prompts(
            for: lineup(status: .done), result: jumpedFirst, history: history, sequence: 8)
        guard case .removeCarAndRerunOthers(let removed, _) = prompts.first?.action else {
            Issue.record("expected removal")
            return
        }
        #expect(removed == carA)
    }

    @Test func removedCarWithNoOthersHasNothingToRerun() throws {
        let history = [acceptedRun(heat: 3, lane: 1, entry: carA, us: nil, outcome: .jumpedRail)]
        let source = lineup(status: .done, lanes: [carA, nil, nil, nil])
        let prompts = try Corrections.prompts(
            for: source, result: jumpedFirst, history: history, sequence: 8)
        #expect(
            prompts == [
                RunPrompt(
                    lane: 1, entry: carA, action: .removeCarAndRerunOthers(remove: carA, rerun: nil))
            ])
    }

    @Test func jumpedRailsAreCountedPerCar() throws {
        let history = [
            acceptedRun(heat: 3, lane: 2, entry: carB, us: nil, outcome: .jumpedRail),
            acceptedRun(heat: 3, lane: 1, entry: carA, us: nil, outcome: .dnf),
        ]
        let prompts = try Corrections.prompts(
            for: lineup(status: .done), result: jumpedFirst, history: history, sequence: 8)
        guard case .rerunHeat = prompts.first?.action else {
            Issue.record("expected a re-run prompt")
            return
        }
    }

    @Test func disabledPromptsRemovalWhateverTheHistory() throws {
        let history = [acceptedRun(heat: 3, lane: 3, entry: carC, us: nil, outcome: .jumpedRail)]
        let prompts = try Corrections.prompts(
            for: lineup(status: .done), result: result(.finished, .finished, .disabled, .finished),
            history: history, sequence: 8)
        #expect(prompts == [RunPrompt(lane: 3, entry: carC, action: .removeCar)])
    }

    @Test func finishedAndDnfProduceNoPrompts() throws {
        let prompts = try Corrections.prompts(
            for: lineup(status: .done), result: result(.finished, .dnf, .finished, .dnf), history: [],
            sequence: 8)
        #expect(prompts.isEmpty)
    }

    @Test func promptsAreOrderedByLaneWhateverTheResultOrder() throws {
        let reversed = result(.disabled, .finished, .finished, .jumpedRail).reversed()
        let prompts = try Corrections.prompts(
            for: lineup(status: .done), result: Array(reversed), history: [], sequence: 8)
        #expect(prompts.map(\.lane) == [1, 4])
    }

    @Test func promptForALaneWithoutACarThrows() {
        let source = lineup(status: .done, lanes: [nil, carB, carC, carD])
        #expect(throws: CorrectionError.noCarInLane(1)) {
            try Corrections.prompts(for: source, result: jumpedFirst, history: [], sequence: 8)
        }
    }

    private static let reviewable: [HeatStatus] = [.staged, .armed, .running, .done]
    private static let notReviewable: [HeatStatus] = [.queued, .voided]
    private static let priorJump = [
        acceptedRun(heat: 3, lane: 1, entry: carA, us: nil, outcome: .jumpedRail)
    ]

    @Test(arguments: [HeatStatus.queued, .voided])
    func firstJumpedRailNeedsAResultToReview(status: HeatStatus) {
        #expect(throws: CorrectionError.noResultToReview(status)) {
            try Corrections.prompts(
                for: lineup(status: status), result: jumpedFirst, history: [], sequence: 8)
        }
    }

    @Test(arguments: [HeatStatus.queued, .voided])
    func repeatedJumpedRailNeedsAResultToReview(status: HeatStatus) {
        #expect(throws: CorrectionError.noResultToReview(status)) {
            try Corrections.prompts(
                for: lineup(status: status), result: jumpedFirst, history: Self.priorJump,
                sequence: 8)
        }
    }

    @Test(arguments: [HeatStatus.queued, .voided])
    func repeatedJumpedRailOfTheOnlyCarStillNeedsAResultToReview(status: HeatStatus) {
        #expect(throws: CorrectionError.noResultToReview(status)) {
            try Corrections.prompts(
                for: lineup(status: status, lanes: [carA, nil, nil, nil]), result: jumpedFirst,
                history: Self.priorJump, sequence: 8)
        }
    }

    @Test(arguments: [HeatStatus.queued, .voided])
    func disabledNeedsAResultToReview(status: HeatStatus) {
        #expect(throws: CorrectionError.noResultToReview(status)) {
            try Corrections.prompts(
                for: lineup(status: status),
                result: result(.disabled, .finished, .finished, .finished), history: [], sequence: 8)
        }
    }

    @Test(arguments: [HeatStatus.staged, .armed, .running, .done])
    func disabledPromptsRemovalInEveryReviewableStatus(status: HeatStatus) throws {
        let prompts = try Corrections.prompts(
            for: lineup(status: status), result: result(.disabled, .finished, .finished, .finished),
            history: [], sequence: 8)
        #expect(prompts == [RunPrompt(lane: 1, entry: carA, action: .removeCar)])
    }

    @Test(arguments: [HeatStatus.staged, .armed, .running, .done])
    func repeatedJumpOfTheOnlyCarHasNothingToRerunInEveryReviewableStatus(
        status: HeatStatus
    ) throws {
        let prompts = try Corrections.prompts(
            for: lineup(status: status, lanes: [carA, nil, nil, nil]), result: jumpedFirst,
            history: Self.priorJump, sequence: 8)
        #expect(
            prompts == [
                RunPrompt(
                    lane: 1, entry: carA, action: .removeCarAndRerunOthers(remove: carA, rerun: nil))
            ])
    }

    @Test(arguments: [0, 1, 5])
    func promptsRejectUnsupportedLaneCountsBeforeCheckingStatus(laneCount: Int) {
        #expect(throws: PlanError.unsupportedLaneCount(laneCount)) {
            try Corrections.prompts(
                for: lineup(status: .queued, lanes: carIDs(laneCount)), result: [], history: [],
                sequence: 8)
        }
    }

    @Test func threeLaneSecondJumpKeepsTheOtherLanes() throws {
        let prompts = try Corrections.prompts(
            for: lineup(status: .done, lanes: carIDs(3)),
            result: result(.finished, .jumpedRail, .finished),
            history: [
                acceptedRun(heat: 3, lane: 2, entry: carB, us: nil, outcome: .jumpedRail)
            ], sequence: 8)
        let others = PlannedHeat(
            groupKey: "level-1", stage: .main, kind: .oneOff, sequence: 8, counts: true,
            lanes: [carA, nil, carC])
        #expect(
            prompts == [
                RunPrompt(
                    lane: 2, entry: carB,
                    action: .removeCarAndRerunOthers(remove: carB, rerun: others))
            ])
    }

    @Test func emptyLineupWithAJumpedLaneThrows() {
        #expect(throws: CorrectionError.noCarInLane(1)) {
            try Corrections.prompts(
                for: lineup(status: .done, lanes: [nil, nil, nil, nil]), result: jumpedFirst,
                history: [], sequence: 8)
        }
    }
}
