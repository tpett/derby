/// Steps come up last place first. The host decides when each reveal happens.
struct PodiumReveal: Equatable {
    private var order: [Int]
    private var revealed = 0

    init(places: [Int]) {
        order = Self.order(places)
    }

    var visiblePlaces: Set<Int> { Set(order.prefix(revealed)) }
    var remaining: Int { order.count - revealed }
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

    /// Progress survives a refresh only when the podium still has the same places.
    mutating func update(places: [Int]) {
        let next = Self.order(places)
        if next != order {
            order = next
            revealed = 0
        }
    }

    private static func order(_ places: [Int]) -> [Int] {
        Set(places).sorted(by: >)
    }
}
