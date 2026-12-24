import Foundation
import IOKit.pwr_mgt

final class SleepAssertions {
    private var activity: NSObjectProtocol?
    private var displayAssertion = IOPMAssertionID(0)
    private var systemAssertion = IOPMAssertionID(0)
    private let reason = "Derby projector spike M0.5a"

    var hasActivity: Bool { activity != nil }
    var hasIOPM: Bool { displayAssertion != 0 }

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
        if on, displayAssertion == 0 {
            let d = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn), reason as CFString, &displayAssertion)
            let s = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn), reason as CFString, &systemAssertion)
            SpikeLog.shared.evt(
                "sleep IOPMAssertion created display=\(d) id=\(displayAssertion) system=\(s) id=\(systemAssertion)")
        } else if !on, displayAssertion != 0 {
            IOPMAssertionRelease(displayAssertion)
            IOPMAssertionRelease(systemAssertion)
            displayAssertion = 0
            systemAssertion = 0
            SpikeLog.shared.evt("sleep IOPMAssertion released")
        }
    }

    func releaseAll() {
        setActivity(false)
        setIOPM(false)
    }
}
