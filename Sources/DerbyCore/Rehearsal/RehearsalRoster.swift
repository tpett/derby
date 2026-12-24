/// One invented racer for a rehearsal, with what the check-in desk does with the car.
public struct RehearsalCar: Hashable, Sendable {
    public enum Registration: Hashable, Sendable {
        /// Entered before race day. A nil number is filled in by Assign numbers.
        case preRegistered(carNumber: Int?)
        /// Arrives at the desk unregistered and stays unnumbered.
        case walkUp
    }

    public enum CheckIn: Hashable, Sendable {
        case absent
        /// `moveToOpen` is the desk's answer to a failed inspection.
        case weighed(Weight, inspection: Inspection, moveToOpen: Bool)
    }

    public var racerName: String
    public var carName: String
    /// The class at registration; `moveToOpen` changes it at check-in.
    public var `class`: RacerClass
    /// Position among the program levels in their order. Nil only for some Open cars.
    public var levelIndex: Int?
    public var bodyType: BodyType
    public var registration: Registration
    public var checkIn: CheckIn
}

/// A fixed set of check-in situations over invented names, shuffled by a seed so the same seed
/// always gives the same racers.
public enum RehearsalRoster {
    public static let carCount = 24

    private enum Role {
        case walkUp, overLimit, absent, needsInspection, failedToOpen
        case open, openWithLevel, atLimit, ready
    }

    private static let roles: [Role] =
        [.walkUp, .overLimit, .absent, .needsInspection, .failedToOpen, .open, .open, .openWithLevel, .atLimit]
        + Array(repeating: .ready, count: carCount - 9)

    private static let unnumberedPositions: Set<Int> = [4, 11, 17]

    public static func cars(seed: UInt64) -> [RehearsalCar] {
        var generator = SplitMix64(seed: seed)
        let roles = StableShuffle.shuffled(roles, using: &generator)
        let firsts = StableShuffle.shuffled(firstNames, using: &generator)
        let lasts = StableShuffle.shuffled(lastNames, using: &generator)
        let describing = StableShuffle.shuffled(adjectives, using: &generator)
        let named = StableShuffle.shuffled(nouns, using: &generator)
        var numbers = StableShuffle.shuffled(Array(1...60), using: &generator).makeIterator()

        var cars: [RehearsalCar] = []
        var preRegistered = 0
        var officialCount = 0
        for (index, role) in roles.enumerated() {
            let registration: RehearsalCar.Registration
            if role == .walkUp {
                registration = .walkUp
            } else {
                defer { preRegistered += 1 }
                registration = .preRegistered(
                    carNumber: unnumberedPositions.contains(preRegistered) ? nil : numbers.next())
            }
            let isOpen = role == .open || role == .openWithLevel
            var levelIndex: Int?
            if role == .openWithLevel {
                levelIndex = Int(StableShuffle.below(UInt64(Level.defaults.count), using: &generator))
            } else if !isOpen {
                levelIndex = officialCount % Level.defaults.count
                officialCount += 1
            }
            cars.append(
                RehearsalCar(
                    racerName: firsts[index] + " " + lasts[index],
                    carName: describing[index] + " " + named[index],
                    class: isOpen ? .open : .official, levelIndex: levelIndex,
                    bodyType: StableShuffle.below(2, using: &generator) == 0 ? .wood : .printed,
                    registration: registration, checkIn: checkIn(role, using: &generator)))
        }
        return cars
    }

    private static func checkIn(_ role: Role, using generator: inout SplitMix64) -> RehearsalCar.CheckIn {
        func underLimit() -> Weight {
            Weight(hundredths: 450 + Int(StableShuffle.below(50, using: &generator)))
        }
        switch role {
        case .absent:
            return .absent
        case .overLimit:
            let over = Weight(hundredths: 501 + Int(StableShuffle.below(25, using: &generator)))
            return .weighed(over, inspection: .passed, moveToOpen: false)
        case .needsInspection:
            return .weighed(underLimit(), inspection: .none, moveToOpen: false)
        case .failedToOpen:
            return .weighed(underLimit(), inspection: .failed, moveToOpen: true)
        case .atLimit:
            return .weighed(Weight(parsing: "5.009")!, inspection: .passed, moveToOpen: false)
        case .walkUp, .open, .openWithLevel, .ready:
            return .weighed(underLimit(), inspection: .passed, moveToOpen: false)
        }
    }

    private static let firstNames = [
        "Ansel", "Bram", "Calla", "Dov", "Elowen", "Fitch", "Gwyn", "Hollis", "Ione", "Jory", "Kestrel", "Linus",
        "Maren", "Nico", "Orla", "Pike", "Quill", "Rowan", "Sorrel", "Tamsin", "Ulric", "Vesper", "Wren", "Xanthe",
        "Yarrow", "Zeke", "Alder", "Briar", "Clove", "Dune",
    ]

    private static let lastNames = [
        "Fernwhistle", "Brambletoe", "Quillfeather", "Marshpipe", "Thistledown", "Copperwick", "Larkspur",
        "Nettlebrook",
        "Oakenshaw", "Pebblewright", "Ravenmoor", "Sedgewick", "Tumbleford", "Underhill", "Vexley", "Willowmere",
        "Ashgrove", "Bellwether", "Cinderby", "Driftwood", "Emberly", "Foxglove", "Gablewick", "Hazelthorn",
        "Ironbark", "Juniperson",
    ]

    private static let adjectives = [
        "Thunder", "Turbo", "Rocket", "Cosmic", "Blazing", "Swift", "Mighty", "Nimble", "Crimson", "Electric",
        "Silent", "Golden", "Wild", "Frosty", "Dizzy", "Lucky", "Rapid", "Shadow", "Solar", "Velvet", "Jolly",
        "Zesty", "Sneaky", "Plucky", "Stormy", "Brave",
    ]

    private static let nouns = [
        "Biscuit", "Comet", "Badger", "Arrow", "Pickle", "Falcon", "Waffle", "Meteor", "Otter", "Bullet", "Pebble",
        "Rhino", "Noodle", "Bolt", "Walrus", "Lantern", "Hornet", "Pretzel", "Dart", "Mango", "Trout", "Wombat",
        "Acorn", "Kestrel", "Gadget", "Marble",
    ]
}
