import Foundation
import Testing

@testable import DerbyCore

private func car(
    class cls: RacerClass, checkedIn: Bool = true, weight: Int? = 500,
    inspection: Inspection = .passed, override: Bool = false,
    withdrawn: Bool = false, removed: Bool = false
) -> Entry {
    Entry(
        id: EntryID(1), racerName: "Test Racer", carName: "Zoom", carNumber: 7,
        levelID: cls == .official ? LevelID(1) : nil, class: cls, bodyType: .printed,
        checkedIn: checkedIn, weight: weight.map(Weight.init(hundredths:)), inspection: inspection,
        overrideReady: override, withdrawnAt: withdrawn ? Date(timeIntervalSince1970: 1) : nil,
        removedAt: removed ? Date(timeIntervalSince1970: 2) : nil, removedReason: nil)
}

@Suite struct SchedulingEligibilityTests {
    let limit = Weight(hundredths: 500)

    @Test func officialNeedsReady() {
        #expect(car(class: .official).schedulingEligibility(weightLimit: limit) == .eligible)
        for c in [
            car(class: .official, checkedIn: false), car(class: .official, weight: nil),
            car(class: .official, weight: 501), car(class: .official, inspection: .none),
            car(class: .official, inspection: .failed),
        ] {
            #expect(c.schedulingEligibility(weightLimit: limit) == .ineligible)
        }
    }

    @Test func openNeedsOnlyPresence() {
        #expect(
            car(class: .open, weight: nil, inspection: .failed).schedulingEligibility(weightLimit: limit) == .eligible)
        #expect(car(class: .open, weight: 900).schedulingEligibility(weightLimit: limit) == .eligible)
        #expect(car(class: .open, checkedIn: false).schedulingEligibility(weightLimit: limit) == .ineligible)
    }

    @Test func overrideMakesEligibleAndIsReportedForLogging() {
        #expect(
            car(class: .official, weight: 501, override: true).schedulingEligibility(weightLimit: limit) == .overridden)
        #expect(
            car(class: .open, checkedIn: false, override: true).schedulingEligibility(weightLimit: limit) == .overridden
        )
    }

    @Test func overrideNotReportedWhenNotNeeded() {
        #expect(car(class: .official, override: true).schedulingEligibility(weightLimit: limit) == .eligible)
        #expect(car(class: .open, override: true).schedulingEligibility(weightLimit: limit) == .eligible)
    }

    @Test func withdrawnAndRemovedNeverSchedule() {
        #expect(
            car(class: .official, override: true, withdrawn: true).schedulingEligibility(weightLimit: limit)
                == .ineligible)
        #expect(car(class: .open, removed: true).schedulingEligibility(weightLimit: limit) == .ineligible)
        #expect(!car(class: .open, override: true, removed: true).isSchedulable(weightLimit: limit))
    }

    @Test func isSchedulableMatchesEligibility() {
        #expect(car(class: .official).isSchedulable(weightLimit: limit))
        #expect(car(class: .official, weight: 501, override: true).isSchedulable(weightLimit: limit))
        #expect(!car(class: .official, weight: 501).isSchedulable(weightLimit: limit))
    }
}
