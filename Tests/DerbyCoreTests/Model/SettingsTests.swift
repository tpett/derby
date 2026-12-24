import Testing

@testable import DerbyCore

@Suite struct SettingsTests {
    @Test func defaultsFollowDecisions() {
        let s = Settings()
        #expect(s.laneCount == 4)
        #expect(s.grouping == .mixed)
        #expect(s.dropSlowest)
        #expect(s.weightLimit == Weight(hundredths: 500))
        #expect(s.awardsPerLevel == 3)
        #expect(s.finalistsPerLevel == 1)
        #expect(s.openClassEnabled)
        #expect(s.championEnabled)
        #expect(s.resultSeconds == 20)
        #expect(s.standingsSeconds == 15)
        #expect(!s.stageAndArm)
        #expect(s.standingsTopN == nil)
    }

    @Test func idsAreDistinctTypes() {
        #expect(EntryID(1) == EntryID(1))
        #expect(LevelID(1) < LevelID(2))
    }

    @Test func defaultLevelsAreTheFivePrograms() {
        #expect(Level.defaults.map(\.name) == ["Foxes", "Hawks", "Mountain Lions", "Navigators", "Adventurers"])
        #expect(Level.defaults.map(\.sortOrder) == [0, 1, 2, 3, 4])
        #expect(Level.defaults.allSatisfy { $0.enabled })
    }
}
