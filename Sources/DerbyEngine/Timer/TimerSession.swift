import DerbyTimer

/// The attached adapter and the work scheduled on its behalf.
@MainActor
final class TimerSession {
    let adapter: any TimerAdapter
    let scheduler: any TimerScheduler
    var pump: Task<Void, Never>?
    var retry: TimerScheduledTask?
    var timeout: TimerScheduledTask?

    init(adapter: any TimerAdapter, scheduler: any TimerScheduler) {
        self.adapter = adapter
        self.scheduler = scheduler
    }

    func cancelScheduled() {
        retry?.cancel()
        retry = nil
        timeout?.cancel()
        timeout = nil
    }
}
