import DerbyCore

struct DecidedAward: Equatable {
    var title: String
    var winner: EntryID
}

struct DesignAwardGroup: Equatable {
    var level: AwardScope<LevelID>
    var bodyType: AwardScope<BodyType>
    var label: String
    var awards: [DecidedAward]
    var undecidedCount: Int

    var isEmpty: Bool { awards.isEmpty }
}

enum DesignAwardGroups {
    /// Groups in report order, each holding only its decided awards.
    static func groups(report: DesignAwardReport) -> [DesignAwardGroup] {
        var groups: [DesignAwardGroup] = []
        for result in report.awards {
            let index =
                groups.firstIndex { $0.level == result.key.level && $0.bodyType == result.key.bodyType }
                ?? {
                    groups.append(
                        DesignAwardGroup(
                            level: result.key.level, bodyType: result.key.bodyType,
                            label: result.groupLabel, awards: [], undecidedCount: 0))
                    return groups.count - 1
                }()
            if case .decided(let winner, _) = result.status {
                groups[index].awards.append(DecidedAward(title: result.title, winner: winner))
            } else {
                groups[index].undecidedCount += 1
            }
        }
        return groups
    }
}

struct OmittedAward: Equatable {
    var groupLabel: String
    var title: String
}

/// What Race Control shows before putting design awards on the projector with some undecided.
struct DesignAwardsWarning: Equatable {
    var omitted: [OmittedAward]

    static func check(report: DesignAwardReport) -> DesignAwardsWarning? {
        let omitted = report.awards.compactMap { result -> OmittedAward? in
            if case .decided = result.status { return nil }
            return OmittedAward(groupLabel: result.groupLabel, title: result.title)
        }
        return omitted.isEmpty ? nil : DesignAwardsWarning(omitted: omitted)
    }

    var message: String {
        var labels: [String] = []
        var titles: [String: [String]] = [:]
        for award in omitted {
            if titles[award.groupLabel] == nil { labels.append(award.groupLabel) }
            titles[award.groupLabel, default: []].append(award.title)
        }
        let detail = labels.map { "\($0): \(titles[$0]!.joined(separator: ", "))" }
            .joined(separator: "; ")
        let noun = omitted.count == 1 ? "design award is" : "design awards are"
        return "\(omitted.count) \(noun) undecided and will be left out: \(detail)."
    }
}
