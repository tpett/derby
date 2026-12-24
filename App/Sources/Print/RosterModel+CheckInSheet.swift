import DerbyEngine

extension CheckInSheetPaginator {
    @MainActor
    static func pages(engine: RaceEngine) -> [CheckInSheetPage] {
        let snapshot = engine.snapshot
        return pages(
            title: snapshot.event.title, roster: snapshot.roster, levels: snapshot.levels,
            weightLimit: snapshot.settings.weightLimit)
    }
}

extension RosterModel {
    var checkInSheetPages: [CheckInSheetPage] { CheckInSheetPaginator.pages(engine: engine) }
}
