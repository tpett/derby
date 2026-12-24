import DerbyCore

struct HeatName: Equatable {
    var title: String
    var total: String?

    var text: String { total.map { "\(title) \($0)" } ?? title }
}

enum HeatNaming {
    static func name(of heat: SceneHeat, in heats: [SceneHeat]) -> HeatName {
        let prefix = heat.stage == .champion || heat.stage == .championRunoff ? ChampionLabels.prefix : ""
        if heat.stage == .runoff || heat.stage == .championRunoff {
            return HeatName(title: "Run-off")
        }
        if heat.kind == .oneOff {
            return HeatName(title: prefix + "Extra heat")
        }
        var counted = heats.filter {
            $0.kind == .scheduled && $0.stage == heat.stage && ($0.status != .voided || $0.id == heat.id)
        }
        if !counted.contains(where: { $0.id == heat.id }) { counted.append(heat) }
        let number = counted.filter { $0.sequence < heat.sequence }.count + 1
        return HeatName(title: "\(prefix)Heat \(number)", total: "of \(counted.count)")
    }
}
