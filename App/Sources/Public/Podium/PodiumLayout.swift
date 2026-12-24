import DerbyCore

struct PodiumCarLayout: Equatable {
    var entry: EntryID
    var slotWidth: Int
    var photo: PhotoSize?
    var labelHeight: Int
}

struct PodiumStepLayout: Equatable {
    var place: Int
    var width: Int
    var cars: [PodiumCarLayout]
    var pedestalHeight: Int

    var labelHeight: Int { cars.map(\.labelHeight).max() ?? 0 }
    var height: Int { pedestalHeight + labelHeight }
}

enum PodiumLayout {
    static let contentWidth = 1728
    static let contentHeight = 912
    static let gap = 32
    static let photoGap = 10
    static let captionSize = 30
    static let averageSize = 52
    private static let captionHeight = 41
    private static let labelSpacing = 6
    private static let labelBottomPadding = 28

    static func displayOrder(_ steps: [PodiumStep]) -> [PodiumStep] {
        let sorted = steps.sorted { $0.place < $1.place }
        guard let winner = sorted.first else { return [] }
        let rest = Array(sorted.dropFirst())
        let left = rest.first.map { [$0] } ?? []
        return left + [winner] + rest.dropFirst()
    }

    static func steps(_ steps: [PodiumStep], photos: Set<EntryID>) -> [PodiumStepLayout] {
        let ordered = displayOrder(steps)
        let available = contentWidth - gap * max(0, ordered.count - 1)
        let demand = ordered.reduce(0) { $0 + slotWidth(place: $1.place) * $1.cars.count }
        return ordered.map { step in
            let base = slotWidth(place: step.place)
            let slot = demand > available ? IntMath.mulDiv(base, available, demand) : base
            let cars = step.cars.map { car -> PodiumCarLayout in
                let photo =
                    photos.contains(car.entry) ? PhotoSize(fittingWidth: min(photoWidth(place: step.place), slot)) : nil
                let label =
                    (photo.map { $0.height + photoGap } ?? 0) + nameSize(place: step.place)
                    + labelSpacing + captionHeight + labelSpacing + averageSize + labelBottomPadding
                return PodiumCarLayout(entry: car.entry, slotWidth: slot, photo: photo, labelHeight: label)
            }
            return PodiumStepLayout(
                place: step.place, width: slot * cars.count, cars: cars,
                pedestalHeight: pedestalHeight(step.place))
        }
    }

    static let nameGutter = 16

    static func nameBox(slotWidth: Int) -> Int {
        max(0, slotWidth - 2 * nameGutter)
    }

    static func slotWidth(place: Int) -> Int {
        place == 1 ? 580 : 520
    }

    static func photoWidth(place: Int) -> Int {
        place == 1 ? 216 : 192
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
