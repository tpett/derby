public enum LaneAssignmentMethod: String, Sendable, Hashable {
    case randomDraw
    case judgeChoice
}

public struct RunOffLaneSlot: Sendable, Hashable {
    public var lane: Int
    public var entry: EntryID

    public init(lane: Int, entry: EntryID) {
        self.lane = lane
        self.entry = entry
    }
}

public struct RunOffHeatPlan: Sendable, Hashable {
    public var slots: [RunOffLaneSlot]
}

/// The lane assignment for a run-off, which is also the log of the draw.
public struct RunOffPlan: Sendable, Hashable {
    public var tied: Set<EntryID>
    public var method: LaneAssignmentMethod
    public var heats: [RunOffHeatPlan]

    public func round(heatIDs: Set<Int>) -> RunOffRound {
        RunOffRound(tied: tied, heatIDs: heatIDs)
    }
}

public enum RunOffPlanError: Error, Sendable, Hashable {
    case needsAtLeastTwoCars
    case invalidLaneCount
    case duplicateCar(EntryID)
    case carsDoNotMatchTie
    case laneOutOfRange(Int)
    case laneUsedTwice(heat: Int, lane: Int)
    case emptyHeat
    case unnecessaryHeatSplit
}

public enum RunOffPlanner {
    public static func draw(
        tied: [EntryID], laneCount: Int, using generator: inout some RandomNumberGenerator
    ) throws -> RunOffPlan {
        let cars = try validated(tied, laneCount: laneCount)
        let order = cars.shuffled(using: &generator)
        let heatCount = (order.count + laneCount - 1) / laneCount
        let base = order.count / heatCount
        let larger = order.count % heatCount
        var heats: [RunOffHeatPlan] = []
        var index = 0
        for heat in 0..<heatCount {
            let size = base + (heat < larger ? 1 : 0)
            let lanes = (1...laneCount).shuffled(using: &generator).prefix(size).sorted()
            let members = order[index..<index + size]
            heats.append(
                RunOffHeatPlan(
                    slots: zip(lanes, members).map { RunOffLaneSlot(lane: $0, entry: $1) }))
            index += size
        }
        return RunOffPlan(tied: Set(cars), method: .randomDraw, heats: heats)
    }

    /// The same seed always draws the same lanes, so the seed alone reproduces the draw.
    public static func draw(tied: [EntryID], laneCount: Int, seed: UInt64) throws -> RunOffPlan {
        var generator = SplitMix64(seed: seed)
        return try draw(tied: tied, laneCount: laneCount, using: &generator)
    }

    public static func judgeChoice(
        tied: [EntryID], laneCount: Int, heats: [[RunOffLaneSlot]]
    ) throws -> RunOffPlan {
        let cars = try validated(tied, laneCount: laneCount)
        var seen = Set<EntryID>()
        var plans: [RunOffHeatPlan] = []
        for (index, slots) in heats.enumerated() {
            guard !slots.isEmpty else { throw RunOffPlanError.emptyHeat }
            var lanes = Set<Int>()
            for slot in slots {
                guard (1...laneCount).contains(slot.lane) else {
                    throw RunOffPlanError.laneOutOfRange(slot.lane)
                }
                guard lanes.insert(slot.lane).inserted else {
                    throw RunOffPlanError.laneUsedTwice(heat: index, lane: slot.lane)
                }
                guard seen.insert(slot.entry).inserted else {
                    throw RunOffPlanError.duplicateCar(slot.entry)
                }
            }
            plans.append(RunOffHeatPlan(slots: slots.sorted { $0.lane < $1.lane }))
        }
        guard seen == Set(cars) else { throw RunOffPlanError.carsDoNotMatchTie }
        guard plans.count == (cars.count + laneCount - 1) / laneCount else {
            throw RunOffPlanError.unnecessaryHeatSplit
        }
        return RunOffPlan(tied: seen, method: .judgeChoice, heats: plans)
    }

    private static func validated(_ tied: [EntryID], laneCount: Int) throws -> [EntryID] {
        guard laneCount >= 1 else { throw RunOffPlanError.invalidLaneCount }
        let cars = tied.sorted()
        for (a, b) in zip(cars, cars.dropFirst()) where a == b {
            throw RunOffPlanError.duplicateCar(a)
        }
        guard cars.count >= 2 else { throw RunOffPlanError.needsAtLeastTwoCars }
        return cars
    }
}
