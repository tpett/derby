enum PodiumLayout {
    /// The winner stands in the middle with the runner-up on the left and third on the right.
    static func displayOrder(_ steps: [PodiumStep]) -> [PodiumStep] {
        let sorted = steps.sorted { $0.place < $1.place }
        guard let winner = sorted.first else { return [] }
        let rest = Array(sorted.dropFirst())
        let left = rest.first.map { [$0] } ?? []
        return left + [winner] + rest.dropFirst()
    }

    static func pedestalHeight(_ place: Int) -> Int {
        switch place {
        case 1: 410
        case 2: 290
        case 3: 200
        default: 140
        }
    }

    static func nameSize(place: Int) -> Int {
        place == 1 ? NameSize.podiumWinner : NameSize.podium
    }
}
