import DerbyCore
import DerbyStore
import Foundation

public enum RehearsalEvent {
    public static let title = "Rehearsal Derby"
    public static let troopLine = "Invented racers only"

    @MainActor
    public static func fill(_ engine: RaceEngine, seed: UInt64) throws {
        guard engine.snapshot.roster.isEmpty else { throw EngineError.rehearsalNeedsEmptyEvent }
        let levels = engine.snapshot.levels.filter(\.enabled).sorted { $0.sortOrder < $1.sortOrder }
        guard levels.count >= Level.defaults.count else { throw EngineError.rehearsalNeedsEveryLevel }
        let cars = RehearsalRoster.cars(seed: seed)
        func details(_ car: RehearsalCar) -> EntryDetails {
            EntryDetails(
                racerName: car.racerName, carName: car.carName,
                levelID: car.levelIndex.flatMap { levels[$0].id }, class: car.class, bodyType: car.bodyType)
        }

        try engine.setTitle(title)
        try engine.setTroopLine(troopLine)

        var registered: [(car: RehearsalCar, id: EntryID)] = []
        for car in cars {
            guard case .preRegistered(let number) = car.registration else { continue }
            registered.append((car, try engine.addEntry(details(car), carNumber: number)))
        }
        try engine.assignNumbers()

        let numbers = Dictionary(uniqueKeysWithValues: engine.snapshot.roster.map { ($0.id, $0.carNumber) })
        for (car, id) in registered {
            try checkIn(car, id: id, carNumber: numbers[id] ?? nil, details: details(car), engine)
        }
        for car in cars where car.registration == .walkUp {
            try checkIn(car, id: nil, carNumber: nil, details: details(car), engine)
        }
    }

    @MainActor
    public static func create(
        at folder: URL, seed: UInt64, clock: @escaping @Sendable () -> Timestamp = RaceEngine.systemClock
    ) throws {
        let store = try EventStore.create(at: folder)
        defer { try? store.close() }
        try fill(try RaceEngine(store: store, clock: clock), seed: seed)
        try store.moveWriteAheadLogIntoDatabase()
    }

    @MainActor
    private static func checkIn(
        _ car: RehearsalCar, id: EntryID?, carNumber: Int?, details: EntryDetails, _ engine: RaceEngine
    ) throws {
        guard case .weighed(let weight, let inspection, let moveToOpen) = car.checkIn else { return }
        try engine.saveCheckIn(
            id,
            CheckInSave(
                details: details, carNumber: carNumber, weight: weight, inspection: inspection,
                moveToOpen: moveToOpen))
    }
}
