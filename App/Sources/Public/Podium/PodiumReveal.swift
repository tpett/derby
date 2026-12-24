import DerbyCore

struct PodiumReveal: Equatable {
    private struct Identity: Equatable {
        var group: PodiumGroup
        var cars: [Int: [EntryID]]

        init(group: PodiumGroup, steps: [PodiumStep]) {
            self.group = group
            cars = Dictionary(
                steps.map { ($0.place, $0.cars.map(\.entry).sorted()) }, uniquingKeysWith: { $0 + $1 })
        }

        var order: [Int] { cars.keys.sorted(by: >) }
    }

    private var identity: Identity
    private var revealed = 0

    init(group: PodiumGroup, steps: [PodiumStep]) {
        identity = Identity(group: group, steps: steps)
    }

    var visiblePlaces: Set<Int> { Set(identity.order.prefix(revealed)) }
    var remaining: Int { identity.order.count - revealed }
    var isComplete: Bool { remaining == 0 }

    @discardableResult
    mutating func revealNext() -> Bool {
        guard remaining > 0 else { return false }
        revealed += 1
        return true
    }

    mutating func hideAll() {
        revealed = 0
    }

    mutating func update(group: PodiumGroup, steps: [PodiumStep]) {
        let next = Identity(group: group, steps: steps)
        if next != identity {
            identity = next
            revealed = 0
        }
    }
}
