enum ChampionLabels {
    static let race = "Champion race"
    static let prefix = "\(race) · "
    static let champions = "\(prefix)Champions"

    static func heat(_ number: Int, of total: Int) -> String {
        "\(prefix)Heat \(number) of \(total)"
    }

    static func champions(of levelName: String) -> String { "\(levelName) · Champions" }
}

extension Int {
    func count(_ singular: String, _ plural: String? = nil) -> String {
        "\(self) \(self == 1 ? singular : plural ?? singular + "s")"
    }
}
