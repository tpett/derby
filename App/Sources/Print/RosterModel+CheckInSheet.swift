import DerbyEngine

extension RosterModel {
    var checkInSheetPages: [CheckInSheetPage] {
        let snapshot = engine.snapshot
        return CheckInSheetPaginator.pages(
            title: snapshot.event.title, roster: snapshot.roster, levels: snapshot.levels,
            weightLimit: snapshot.settings.weightLimit)
    }
}
