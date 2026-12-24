import DerbyTimer
import Testing

@testable import DerbyEngine

private let fourTimes = laneResults([1: 3_100_000, 2: 3_200_000, 3: 3_300_000, 4: 3_400_000])

@MainActor
@Suite("EngineTimerTimeout")
struct EngineTimerTimeoutTests {
    @Test func nothingIsOfferedBeforeThirtySecondsAfterTheGateOpens() async throws {
        try await withTimerRig { rig in
            try rig.h.addHeat(status: .armed)
            rig.engine.handleTimerEvent(.gateOpened)
            await rig.scheduler.advance(seconds: 29)
            #expect(rig.engine.timerState.noResultHeat == nil)
        }
    }

    @Test func theOfferAppearsThirtySecondsAfterTheGateOpensAndTheHeatDoesNotChange() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .armed)
            rig.engine.handleTimerEvent(.gateOpened)
            await rig.scheduler.advance(seconds: 30)
            #expect(rig.engine.timerState.noResultHeat == seeded.heat)
            #expect(try rig.h.heatStatus(seeded.heat) == .running)
            #expect(try rig.h.runs(heat: seeded.heat).isEmpty)
        }
    }

    @Test func armingAloneNeverStartsTheTimeout() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            try await rig.engine.armTimer(heat: seeded.heat)
            try rig.h.setHeatStatus(seeded.heat, .armed)
            #expect(rig.scheduler.pendingDelays.isEmpty)
            await rig.scheduler.advance(seconds: 3_600)
            #expect(rig.engine.timerState.noResultHeat == nil)
        }
    }

    @Test func aTimerThatNeverReportsTheGateGetsNoPrompt() async throws {
        try await withTimerRig(faults: [.noGateEvent, .noResult]) { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            try await rig.engine.armTimer(heat: seeded.heat)
            try rig.h.setHeatStatus(seeded.heat, .armed)
            try await rig.sim.runHeat()
            await rig.settle()
            await rig.scheduler.advance(seconds: 3_600)
            #expect(rig.engine.timerState.noResultHeat == nil)
            #expect(try rig.h.heatStatus(seeded.heat) == .armed)
        }
    }

    @Test func aSimulatedGateWithNoResultPromptsAfterTheTimeout() async throws {
        try await withTimerRig(faults: [.noResult]) { rig in
            let seeded = try rig.h.addHeat(status: .staged)
            try await rig.engine.armTimer(heat: seeded.heat)
            try rig.h.setHeatStatus(seeded.heat, .armed)
            try await rig.sim.runHeat()
            await rig.settle()
            #expect(rig.scheduler.pendingDelays == [30])
            await rig.scheduler.advance(seconds: 30)
            #expect(rig.engine.timerState.noResultHeat == seeded.heat)
        }
    }

    @Test func aResultBeforeTheTimeoutCancelsIt() async throws {
        try await withTimerRig { rig in
            try rig.h.addHeat(status: .armed)
            rig.engine.handleTimerEvent(.gateOpened)
            rig.engine.handleTimerEvent(.result(fourTimes))
            await rig.scheduler.advance(seconds: 30)
            #expect(rig.engine.timerState.noResultHeat == nil)
        }
    }

    @Test func aGateOnAHeatThatIsNotArmedStartsNoTimeout() async throws {
        try await withTimerRig { rig in
            try rig.h.addHeat(status: .staged)
            rig.engine.handleTimerEvent(.gateOpened)
            #expect(rig.scheduler.pendingDelays.isEmpty)
        }
    }

    @Test func aRepeatedGateReportDoesNotRestartTheClock() async throws {
        try await withTimerRig { rig in
            try rig.h.addHeat(status: .armed)
            rig.engine.handleTimerEvent(.gateOpened)
            await rig.scheduler.advance(seconds: 20)
            rig.engine.handleTimerEvent(.gateOpened)
            #expect(rig.scheduler.pendingDelays == [10])
        }
    }

    @Test(arguments: [5, 10, 45])
    func theTimeoutIsAdjustable(seconds: Int) async throws {
        try await withTimerRig { rig in
            try rig.engine.updateTimerSettings { $0.resultTimeoutSeconds = seconds }
            let seeded = try rig.h.addHeat(status: .armed)
            rig.engine.handleTimerEvent(.gateOpened)
            await rig.scheduler.advance(seconds: seconds - 1)
            #expect(rig.engine.timerState.noResultHeat == nil)
            await rig.scheduler.advance(seconds: 1)
            #expect(rig.engine.timerState.noResultHeat == seeded.heat)
        }
    }

    @Test func keepWaitingClearsTheOfferAndAsksAgainAfterAnotherTimeout() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .armed)
            rig.engine.handleTimerEvent(.gateOpened)
            await rig.scheduler.advance(seconds: 30)
            rig.engine.keepWaitingForResult()
            #expect(rig.engine.timerState.noResultHeat == nil)
            await rig.scheduler.advance(seconds: 29)
            #expect(rig.engine.timerState.noResultHeat == nil)
            await rig.scheduler.advance(seconds: 1)
            #expect(rig.engine.timerState.noResultHeat == seeded.heat)
        }
    }

    @Test func aHeatThatLeftRunningBeforeTheTimeoutIsNotOfferedAnything() async throws {
        try await withTimerRig { rig in
            let seeded = try rig.h.addHeat(status: .armed)
            rig.engine.handleTimerEvent(.gateOpened)
            try rig.h.setHeatStatus(seeded.heat, .staged)
            await rig.scheduler.advance(seconds: 30)
            #expect(rig.engine.timerState.noResultHeat == nil)
        }
    }

    @Test func aResultAfterTheOfferClearsIt() async throws {
        try await withTimerRig { rig in
            try rig.h.addHeat(status: .armed)
            rig.engine.handleTimerEvent(.gateOpened)
            await rig.scheduler.advance(seconds: 30)
            rig.engine.handleTimerEvent(.result(fourTimes))
            #expect(rig.engine.timerState.noResultHeat == nil)
        }
    }
}
