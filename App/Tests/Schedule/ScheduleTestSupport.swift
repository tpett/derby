import DerbyCore
import DerbyEngine
import Foundation

@testable import DerbyApp

@MainActor
extension SettingsFixture {
    @discardableResult
    func readyCar(
        _ number: Int, level: Int64 = 1, class racerClass: RacerClass = .official
    ) throws -> EntryID {
        let id = try engine.saveCheckIn(
            nil,
            CheckInSave(
                details: EntryDetails(
                    racerName: "Racer \(number)", carName: "Car \(number)",
                    levelID: LevelID(level), class: racerClass, bodyType: .wood),
                carNumber: number, weight: Weight(hundredths: 450), inspection: .passed))
        try engine.setCheckedIn(id, true)
        return id
    }

    @discardableResult
    func readyUnnumberedCar(level: Int64 = 1, carName: String = "Car") throws -> EntryID {
        let id = try engine.saveCheckIn(
            nil,
            CheckInSave(
                details: EntryDetails(
                    racerName: "Loose", carName: carName, levelID: LevelID(level),
                    class: .official, bodyType: .wood),
                carNumber: nil, weight: Weight(hundredths: 450), inspection: .passed))
        try engine.setCheckedIn(id, true)
        return id
    }

    func readyCars(_ count: Int, level: Int64 = 1, from first: Int = 1) throws {
        for number in first..<(first + count) { try readyCar(number, level: level) }
    }

    func entryID(number: Int) -> EntryID {
        engine.snapshot.roster.first { $0.carNumber == number }!.id
    }
}
