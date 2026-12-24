import Foundation
import Testing

@testable import DerbyTimer

private func openLifecycle() -> LinkLifecycle {
    var lifecycle = LinkLifecycle()
    #expect(lifecycle.requestOpen() == [.openPort])
    #expect(lifecycle.portOpened() == [.emit(.opened)])
    return lifecycle
}

@Test func openedPortForwardsBytesErrorsAndRemoval() {
    var lifecycle = openLifecycle()
    let data = Data([1, 2])
    #expect(lifecycle.portReceived(data) == [.emit(.received(data))])
    #expect(lifecycle.portError(code: 25) == [.emit(.error(code: 25))])
    #expect(lifecycle.portRemoved() == [.emit(.removed)])
    #expect(lifecycle.portRemoved().isEmpty)
}

@Test func openFailureIsReportedAndCloseCompletesImmediately() {
    var lifecycle = LinkLifecycle()
    #expect(lifecycle.requestOpen() == [.openPort])
    #expect(lifecycle.portError(code: 2) == [.emit(.error(code: 2))])
    #expect(lifecycle.requestClose() == [.emit(.closed)])
    #expect(lifecycle.requestOpen() == [.openPort])
}

@Test func closeWaitsForTheLibraryCallbackAndEmitsClosedOnce() {
    var lifecycle = openLifecycle()
    #expect(lifecycle.requestClose() == [.closePort])
    #expect(lifecycle.requestClose().isEmpty)
    #expect(lifecycle.portClosed() == [.emit(.closed)])
    #expect(lifecycle.portClosed().isEmpty)
}

@Test func eventsBetweenCloseAndItsCallbackAreDropped() {
    var lifecycle = openLifecycle()
    _ = lifecycle.requestClose()
    #expect(lifecycle.portReceived(Data([1])).isEmpty)
    #expect(lifecycle.portError(code: ENOTTY).isEmpty)
    #expect(lifecycle.portError(code: EIO).isEmpty)
    #expect(lifecycle.portRemoved().isEmpty)
    #expect(lifecycle.portOpened().isEmpty)
    #expect(lifecycle.requestOpen().isEmpty)
    #expect(lifecycle.portClosed() == [.emit(.closed)])
}

@Test func removalThenCloseThenLateCallbackNeverLeaksIntoTheNextConnection() {
    var lifecycle = openLifecycle()
    #expect(lifecycle.portRemoved() == [.emit(.removed)])
    #expect(lifecycle.requestClose() == [.closePort])
    #expect(lifecycle.requestOpen().isEmpty)
    #expect(lifecycle.portClosed() == [.emit(.closed)])
    #expect(lifecycle.requestOpen() == [.openPort])
    #expect(lifecycle.portOpened() == [.emit(.opened)])
    #expect(lifecycle.portClosed() == [.emit(.removed)])
}

@Test func removalCallbackArrivingBeforeCloseIsConsumedOnce() {
    var lifecycle = openLifecycle()
    #expect(lifecycle.portRemoved() == [.emit(.removed)])
    #expect(lifecycle.portClosed().isEmpty)
    #expect(lifecycle.requestClose() == [.emit(.closed)])
    #expect(lifecycle.requestOpen() == [.openPort])
    #expect(lifecycle.portOpened() == [.emit(.opened)])
    #expect(lifecycle.portReceived(Data([9])) == [.emit(.received(Data([9])))])
}

@Test func closeCallbackWithoutRequestOrRemovalReportsRemoval() {
    var lifecycle = openLifecycle()
    #expect(lifecycle.portClosed() == [.emit(.removed)])
    #expect(lifecycle.requestClose() == [.emit(.closed)])
}

@Test func failedCloseIsReportedNeverAsClosedAndBlocksReopening() {
    var lifecycle = openLifecycle()
    #expect(lifecycle.requestClose() == [.closePort])
    #expect(lifecycle.portCloseFailed(code: 5) == [.emit(.closeFailed(code: 5))])
    #expect(lifecycle.requestOpen() == [.emit(.error(code: 5))])
    #expect(lifecycle.requestClose() == [.emit(.closeFailed(code: 5))])
}

@Test func closeRequestedWhileOpeningTakesEffectOnceTheOpenResolves() {
    var opened = LinkLifecycle()
    _ = opened.requestOpen()
    #expect(opened.requestClose().isEmpty)
    #expect(opened.portOpened() == [.closePort])
    #expect(opened.portClosed() == [.emit(.closed)])

    var failed = LinkLifecycle()
    _ = failed.requestOpen()
    _ = failed.requestClose()
    #expect(failed.portError(code: 2) == [.emit(.closed)])
}

@Test func idleLifecycleIgnoresStaleCallbacks() {
    var lifecycle = LinkLifecycle()
    #expect(lifecycle.portReceived(Data([1])).isEmpty)
    #expect(lifecycle.portError(code: 5).isEmpty)
    #expect(lifecycle.portRemoved().isEmpty)
    #expect(lifecycle.portClosed().isEmpty)
    #expect(lifecycle.portOpened().isEmpty)
    #expect(lifecycle.requestClose() == [.emit(.closed)])
}

@Test func errorWhileClosingOtherThanDeviceGoneIsACloseFailure() {
    var lifecycle = openLifecycle()
    _ = lifecycle.requestClose()
    #expect(lifecycle.portError(code: EBADF) == [.emit(.closeFailed(code: EBADF))])
}

@Test func lateCloseCallbackRecoversAFailedClose() {
    var lifecycle = openLifecycle()
    _ = lifecycle.requestClose()
    _ = lifecycle.portCloseFailed(code: EBADF)
    #expect(lifecycle.portClosed() == [.emit(.closed)])
    #expect(lifecycle.requestOpen() == [.openPort])
}
