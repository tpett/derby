import DerbyCore
import DerbyStore
import Foundation

/// Fills an event with the invented racers of `RehearsalRoster`, using the same engine commands
/// the Roster screen does. Nothing in the app calls it; the `DerbyRehearsal` tool does.
public enum RehearsalEvent {
    public static let title = "Rehearsal Derby"
    public static let troopLine = "Invented racers only"

    /// Registers, numbers and checks in the cars, and marks the event as a rehearsal. The schedule
    /// is left unbuilt. Refuses an event that already has cars, so it never mixes into a real one.
    @MainActor
    public static func fill(_ engine: RaceEngine, seed: UInt64) throws {
        guard engine.snapshot.roster.isEmpty else { throw EngineError.rehearsalNeedsEmptyEvent }
        let cars = RehearsalRoster.cars(seed: seed)
        let levels = engine.snapshot.levels.filter(\.enabled).sorted { $0.sortOrder < $1.sortOrder }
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

    /// Writes a new event package at `folder` and fills it, leaving every row in `event.sqlite` itself
    /// so the package can be copied as it stands. Refuses a path that already exists.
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
