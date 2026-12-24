import Testing

@testable import DerbyCore

struct RehearsalRosterTests {
    private let seed: UInt64 = 2027

    @Test func makesTwentyFourCarsWithDistinctInventedNames() {
        let cars = RehearsalRoster.cars(seed: seed)
        #expect(cars.count == 24)
        #expect(Set(cars.map(\.racerName)).count == 24)
        #expect(Set(cars.map(\.carName)).count == 24)
        #expect(cars.allSatisfy { !$0.racerName.isEmpty && !$0.carName.isEmpty })
    }

    @Test func sameSeedGivesTheSameCarsAndAnotherSeedDoesNot() {
        #expect(RehearsalRoster.cars(seed: seed) == RehearsalRoster.cars(seed: seed))
        #expect(RehearsalRoster.cars(seed: seed) != RehearsalRoster.cars(seed: seed + 1))
    }

    @Test func registeredNumbersAreUniqueAndThreeCarsAwaitAssignNumbers() {
        let cars = RehearsalRoster.cars(seed: seed)
        let numbers: [Int?] = cars.compactMap { car in
            if case .preRegistered(let number) = car.registration { return .some(number) }
            return nil
        }
        #expect(numbers.count == 23)
        #expect(Set(numbers.compactMap { $0 }).count == 20)
        #expect(numbers.compactMap { $0 }.allSatisfy { $0 >= 1 })
        #expect(numbers.filter { $0 == nil }.count == 3)
    }

    @Test func exactlyOneCarArrivesAtTheDeskWithoutANumber() {
        let walkUps = RehearsalRoster.cars(seed: seed).filter { $0.registration == .walkUp }
        #expect(walkUps.count == 1)
        #expect(walkUps[0].class == .official)
        guard case .weighed(_, let inspection, _) = walkUps[0].checkIn else {
            Issue.record("the walk-up car is not checked in")
            return
        }
        #expect(inspection == .passed)
    }

    @Test func theRosterCoversEveryCheckInSituation() {
        let cars = RehearsalRoster.cars(seed: seed)
        var absent = 0
        var overLimit = 0
        var needsInspection = 0
        var failedToOpen = 0
        var atLimit = 0
        for car in cars {
            guard case .weighed(let weight, let inspection, let moveToOpen) = car.checkIn else {
                absent += 1
                continue
            }
            if weight > Weight(hundredths: 500) { overLimit += 1 }
            if weight == Weight(hundredths: 500) { atLimit += 1 }
            if inspection == .none { needsInspection += 1 }
            if inspection == .failed, moveToOpen { failedToOpen += 1 }
        }
        #expect(absent == 1)
        #expect(overLimit == 1)
        #expect(needsInspection == 1)
        #expect(failedToOpen == 1)
        #expect(atLimit == 1)
    }

    @Test func threeCarsRegisterOpenAndOneMovesThereAtCheckIn() {
        let cars = RehearsalRoster.cars(seed: seed)
        let open = cars.filter { $0.class == .open }
        #expect(open.count == 3)
        #expect(open.contains { $0.levelIndex == nil })
        let movedToOpen = cars.filter {
            if case .weighed(_, _, let moved) = $0.checkIn { return moved }
            return false
        }
        #expect(movedToOpen.count == 1)
        #expect(movedToOpen[0].class == .official)
        #expect(movedToOpen[0].levelIndex != nil)
    }

    @Test func everyProgramLevelHasOfficialCarsAndOfficialCarsHaveALevel() {
        let cars = RehearsalRoster.cars(seed: seed)
        let official = cars.filter { $0.class == .official }
        #expect(official.allSatisfy { $0.levelIndex != nil })
        let byLevel = Dictionary(grouping: official, by: \.levelIndex)
        for index in 0..<Level.defaults.count {
            #expect((byLevel[index]?.count ?? 0) >= 3)
        }
    }

    @Test func everyOtherWeightIsUnderTheLimit() {
        let weights = RehearsalRoster.cars(seed: seed).compactMap { car -> Weight? in
            if case .weighed(let weight, _, _) = car.checkIn { return weight }
            return nil
        }
        #expect(weights.count == 23)
        #expect(weights.filter { $0 > Weight(hundredths: 500) }.count == 1)
        #expect(weights.filter { $0 < Weight(hundredths: 450) }.isEmpty)
    }

    @Test func theTruncatedWeightPassesBecausePastTheSecondDecimalIsDropped() {
        let weights = RehearsalRoster.cars(seed: seed).compactMap { car -> Weight? in
            if case .weighed(let weight, _, _) = car.checkIn { return weight }
            return nil
        }
        #expect(weights.contains(Weight(parsing: "5.009")!))
        #expect(Weight(parsing: "5.009")!.isWithin(limit: Weight(hundredths: 500)))
    }
}
