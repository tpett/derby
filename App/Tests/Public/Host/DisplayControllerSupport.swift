import DerbyCore
import DerbyEngine
import XCTest

@testable import DerbyApp

final class ManualDisplayClock: @unchecked Sendable {
    var now = DisplayInstant(microseconds: 1_000_000_000)

    func advance(seconds: Int) { now = DisplayInstant(microseconds: now.microseconds + Int64(seconds) * 1_000_000) }
}

@MainActor
final class PersistLog {
    var writes: [(scene: DisplayScene, hold: Bool)] = []
}

@MainActor
struct ControllerRig {
    let fixture: SettingsFixture
    let clock = ManualDisplayClock()
    let log = PersistLog()
    let controller: PublicDisplayController
    let model: RaceControlModel

    init(_ fixture: SettingsFixture, cars: Int = 4, levels: [Int64] = [1], separate: Bool = false) throws {
        self.fixture = fixture
        for (index, level) in levels.enumerated() {
            try fixture.readyCars(cars, level: level, from: 1 + index * cars)
        }
        try fixture.engine.updateSettings {
            $0.laneCount = 4
            if separate { $0.grouping = .separate }
        }
        try fixture.engine.buildSchedule(seed: 1)
        model = RaceControlModel(engine: fixture.engine)
        let clock = clock
        let log = log
        controller = PublicDisplayController(
            snapshot: fixture.engine.snapshot, seenSerial: fixture.engine.displayEvent?.serial ?? 0,
            clock: { clock.now }, persist: { log.writes.append(($0, $1)) })
    }

    var engine: RaceEngine { fixture.engine }

    func deliver() {
        controller.receive(snapshot: engine.snapshot, notice: engine.displayEvent)
    }

    func raceEveryHeat(tied: Bool) async {
        while model.next != nil {
            await model.stageNext()
            let numbers = model.current!.lanes.map { id in
                id.flatMap { id in engine.snapshot.roster.first { $0.id == id }?.carNumber } ?? 0
            }
            model.type(numbers.map { tied ? "3.0" : "3.\($0)" })
            model.accept()
        }
    }
}
