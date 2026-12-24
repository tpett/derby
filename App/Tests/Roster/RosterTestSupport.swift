import DerbyCore
import DerbyEngine
import Foundation

@testable import DerbyApp

func rosterEntry(
    _ id: Int64, number: Int? = nil, racer: String = "Racer", car: String = "Car",
    level: Int64? = 1, class racerClass: RacerClass = .official, checkedIn: Bool = false,
    weight: Int? = nil, inspection: Inspection = .none, withdrawn: Bool = false,
    removed: Bool = false
) -> Entry {
    Entry(
        id: EntryID(id), racerName: racer, carName: car, carNumber: number,
        levelID: level.map(LevelID.init), class: racerClass, bodyType: .wood,
        checkedIn: checkedIn, weight: weight.map { Weight(hundredths: $0) },
        inspection: inspection, withdrawnAt: withdrawn ? Date(timeIntervalSince1970: 1) : nil,
        removedAt: removed ? Date(timeIntervalSince1970: 1) : nil)
}

let rosterLimit = Weight(hundredths: 500)

let rosterLevels: [Level] = [
    Level(id: LevelID(1), name: "Foxes", sortOrder: 0),
    Level(id: LevelID(2), name: "Hawks", sortOrder: 1),
]

actor RosterGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func open() {
        isOpen = true
        for waiter in waiters { waiter.resume() }
        waiters = []
    }

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }
}
