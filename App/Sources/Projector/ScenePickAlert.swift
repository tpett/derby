import Observation

/// Presents the "Show this scene?" alert for a pending pick. A renewed confirmation is a new alert:
/// the old one is dismissed first, then `representIfPending` shows the new one.
@MainActor @Observable
final class ScenePickAlert {
    var isPresented = false

    @ObservationIgnored private let display: PublicDisplayController?
    @ObservationIgnored private var renewing = false

    init(display: PublicDisplayController?) {
        self.display = display
    }

    var message: String { display?.pendingPick?.message ?? "" }

    func sync() {
        isPresented = display?.pendingPick != nil
    }

    func confirm() {
        isPresented = false
        if case .renewed? = display?.confirmPendingPick() { renewing = true }
    }

    func cancel() {
        isPresented = false
        display?.cancelPendingPick()
    }

    func alertDismissed() {
        isPresented = false
        if renewing {
            renewing = false
        } else {
            display?.cancelPendingPick()
        }
    }

    func representIfPending() {
        isPresented = display?.pendingPick != nil
    }
}
