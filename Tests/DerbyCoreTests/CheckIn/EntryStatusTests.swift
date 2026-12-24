import Foundation
import Testing

@testable import DerbyCore

private func entry(
    checkedIn: Bool = true, weight: Int? = 500, inspection: Inspection = .passed,
    withdrawn: Bool = false, removed: Bool = false, override: Bool = false,
    class cls: RacerClass = .official
) -> Entry {
    Entry(
        id: EntryID(1), racerName: "Test Racer", carName: "Zoom", carNumber: 7,
        levelID: cls == .official ? LevelID(1) : nil, class: cls, bodyType: .wood,
        checkedIn: checkedIn, weight: weight.map(Weight.init(hundredths:)), inspection: inspection,
        overrideReady: override, withdrawnAt: withdrawn ? Date(timeIntervalSince1970: 1) : nil,
        removedAt: removed ? Date(timeIntervalSince1970: 2) : nil,
        removedReason: removed ? "jumped rail twice" : nil)
}

@Suite struct EntryStatusTests {
    let limit = Weight(hundredths: 500)

    @Test func allEightChips() {
        #expect(entry(checkedIn: false).statusChip(weightLimit: limit) == .notHere)
        #expect(entry(weight: nil).statusChip(weightLimit: limit) == .needsWeighIn)
        #expect(entry(weight: 501).statusChip(weightLimit: limit) == .overLimit)
        #expect(entry(inspection: .none).statusChip(weightLimit: limit) == .needsInspection)
        #expect(entry(inspection: .failed).statusChip(weightLimit: limit) == .failedInspection)
        #expect(entry().statusChip(weightLimit: limit) == .ready)
        #expect(entry(withdrawn: true).statusChip(weightLimit: limit) == .withdrawn)
        #expect(entry(removed: true).statusChip(weightLimit: limit) == .removed)
    }

    @Test func chipLabels() {
        #expect(
            StatusChip.allCases.map(\.label) == [
                "Not here", "Needs weigh-in", "Over limit", "Needs inspection",
                "Failed inspection", "Ready", "Withdrawn", "Removed",
            ])
    }

    @Test func removedBeatsWithdrawnAndEverythingElse() {
        #expect(entry(checkedIn: false, withdrawn: true, removed: true).statusChip(weightLimit: limit) == .removed)
        #expect(entry(checkedIn: false, withdrawn: true).statusChip(weightLimit: limit) == .withdrawn)
    }

    @Test func weightLimitComesFromParameter() {
        #expect(entry(weight: 501).statusChip(weightLimit: Weight(hundredths: 510)) == .ready)
    }

    @Test func overLimitBeforeInspectionChips() {
        #expect(entry(weight: 600, inspection: .failed).statusChip(weightLimit: limit) == .overLimit)
    }

    @Test func isReadyOnlyForReadyChip() {
        #expect(entry().isReady(weightLimit: limit))
        #expect(!entry(inspection: .none).isReady(weightLimit: limit))
        #expect(!entry(withdrawn: true).isReady(weightLimit: limit))
    }
}
