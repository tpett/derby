import DerbyCore
import DerbyStore

extension RaceEngine {
    /// What reinstating the car would refill and make up, without writing anything.
    public func previewReinstate(_ id: EntryID) throws -> ReinstatePlan {
        guard let entry = snapshot.roster.first(where: { $0.id == id }) else {
            throw EngineError.entryNotFound(id)
        }
        if entry.isRemoved { throw EngineError.entryRemoved(id) }
        var back = entry
        back.withdrawnAt = nil
        return try MakeUpFacts.load(from: self).reinstate(back)
    }

    /// Withdrawn lanes fill again because heats keep their cars. With `scheduleMakeUps` the
    /// counting heats for the lanes it missed while out are made in the same transaction; a car
    /// that cannot be scheduled then stays withdrawn.
    @discardableResult
    public func reinstate(_ id: EntryID, scheduleMakeUps: Bool = false) throws -> ReinstateOutcome {
        try execute("reinstate-entry") { tx in
            let old = try Self.liveEntry(id, in: tx)
            var new = old
            new.withdrawnAt = nil
            try Self.save(old, new, in: tx)
            let facts = try MakeUpFacts.load(in: tx)
            let entry = Entry(record: new)
            let plan = try facts.reinstate(entry)
            guard scheduleMakeUps else {
                return ReinstateOutcome(refilledLanes: plan.refilledLanes, makeUpHeats: [])
            }
            return ReinstateOutcome(
                refilledLanes: plan.refilledLanes,
                makeUpHeats: try Self.insert(try facts.makeUps(for: entry), in: tx))
        }
    }
}
