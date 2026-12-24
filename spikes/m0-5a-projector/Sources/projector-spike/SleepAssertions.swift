import Foundation
import IOKit.pwr_mgt

final class SleepAssertions {
    private var activity: NSObjectProtocol?
    private var displayAssertion = IOPMAssertionID(0)
    private var systemAssertion = IOPMAssertionID(0)
    private let reason = "Derby projector spike M0.5a"

    var hasActivity: Bool { activity != nil }
    var hasIOPM: Bool { displayAssertion != 0 || systemAssertion != 0 }

    func setActivity(_ on: Bool) {
        if on, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled], reason: reason)
            SpikeLog.shared.evt("sleep ProcessInfo activity begun (idleDisplaySleepDisabled, idleSystemSleepDisabled)")
        } else if !on, let token = activity {
            ProcessInfo.processInfo.endActivity(token)
            activity = nil
            SpikeLog.shared.evt("sleep ProcessInfo activity ended")
        }
    }

    func setIOPM(_ on: Bool) {
        if on {
            if displayAssertion == 0 {
                displayAssertion = create(kIOPMAssertionTypePreventUserIdleDisplaySleep, label: "display")
            }
            if systemAssertion == 0 {
                systemAssertion = create(kIOPMAssertionTypePreventUserIdleSystemSleep, label: "system")
            }
        } else {
            release(&displayAssertion, label: "display")
            release(&systemAssertion, label: "system")
        }
    }

    private func create(_ type: String, label: String) -> IOPMAssertionID {
        var id = IOPMAssertionID(0)
        let status = IOPMAssertionCreateWithName(
            type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), reason as CFString, &id)
        guard status == kIOReturnSuccess else {
            SpikeLog.shared.evt("sleep IOPMAssertion \(label) create failed status=\(status)")
            return 0
        }
        SpikeLog.shared.evt("sleep IOPMAssertion \(label) created id=\(id)")
        return id
    }

    private func release(_ id: inout IOPMAssertionID, label: String) {
        guard id != 0 else { return }
        let status = IOPMAssertionRelease(id)
        SpikeLog.shared.evt("sleep IOPMAssertion \(label) released id=\(id) status=\(status)")
        id = 0
    }

    func releaseAll() {
        setActivity(false)
        setIOPM(false)
    }
}
