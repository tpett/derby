import Testing

@testable import DerbyCore

private let everyScene: [DisplayScene] = [
    .welcome, .nowRacing, .heatResult, .upNext,
    .standings(.allLevels), .standings(.level(LevelID(2))), .standings(.open),
    .standings(.champion),
    .podium(.level(LevelID(7))), .podium(.open), .podium(.champion),
    .designAwards(level: .all, bodyType: .all),
    .designAwards(level: .only(LevelID(1)), bodyType: .only(.wood)),
    .designAwards(level: .only(LevelID(3)), bodyType: .all),
    .designAwards(level: .all, bodyType: .only(.printed)),
]

struct DisplaySceneStorageTests {
    @Test(arguments: everyScene)
    func everySceneRoundTrips(scene: DisplayScene) {
        let stored = scene.storage
        #expect(DisplayScene(storedName: stored.name, parameters: stored.parameters) == scene)
    }

    @Test func storedFormsAreDistinct() {
        let forms = everyScene.map { "\($0.storage.name)|\($0.storage.parameters ?? "")" }
        #expect(Set(forms).count == everyScene.count)
    }

    @Test func plainScenesStoreNoParameters() {
        for scene in [DisplayScene.welcome, .nowRacing, .heatResult, .upNext] {
            #expect(scene.storage.parameters == nil)
        }
    }

    @Test func theInitialStoredSceneIsWelcome() {
        #expect(DisplayScene(storedName: "welcome", parameters: nil) == .welcome)
    }

    @Test(
        arguments: [
            ("nonsense", nil), ("standings", nil), ("standings", "bogus"), ("standings", "level:"),
            ("standings", "level:x"), ("podium", "all"), ("design_awards", nil),
            ("design_awards", "level:1"), ("design_awards", "level:1,body:metal"),
            ("welcome", "level:1"), ("", nil),
        ] as [(String, String?)])
    func unreadableStoredFormsAreRejected(name: String, parameters: String?) {
        #expect(DisplayScene(storedName: name, parameters: parameters) == nil)
    }
}
