enum EventLaunch {
    @MainActor
    static func start(
        recents: any RecentEventsStoring, openEvent: any OpenEventStoring
    ) -> EventSession {
        let session = EventSession(
            recents: RecentEvents(storage: recents), openEventStorage: openEvent)
        session.restoreLastEvent()
        return session
    }
}
