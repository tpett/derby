import Testing

@testable import DerbyCore

private func sec(_ s: Int64) -> DisplayInstant { DisplayInstant(microseconds: s * 1_000_000) }
private func us(_ u: Int64) -> DisplayInstant { DisplayInstant(microseconds: u) }

private let hawks = LevelID(2)
private let foxes = LevelID(1)

private let everyScene: [DisplayScene] = [
    .welcome, .nowRacing, .heatResult, .upNext,
    .standings(.allLevels), .standings(.level(hawks)), .standings(.open), .standings(.champion),
    .podium(.level(hawks)), .podium(.open), .podium(.champion),
    .designAwards(level: .all, bodyType: .all),
    .designAwards(level: .only(foxes), bodyType: .only(.wood)),
]

private func idle(_ scene: DisplayScene = .welcome, hold: Bool = false) -> SceneSequencer {
    SceneSequencer(scene: scene, manualHold: hold, since: sec(0))
}

private func accepted(
    _ raced: DisplayGroup = .level(hawks), at now: DisplayInstant = sec(100),
    settings: Settings = Settings()
) -> SceneSequencer {
    var s = idle()
    s.handle(.accepted(raced: raced), at: now, settings: settings)
    return s
}

private func settings(
    result: Int = 20, standings: Int = 15, topN: Int? = nil, auto: Bool = true,
    grouping: Grouping = .mixed
) -> Settings {
    var s = Settings()
    s.resultSeconds = result
    s.standingsSeconds = standings
    s.standingsTopN = topN
    s.autoShowResult = auto
    s.grouping = grouping
    return s
}

struct DisplayStagingTests {
    @Test(arguments: everyScene)
    func stagingCutsInAtOnce(from scene: DisplayScene) {
        var s = idle(scene, hold: true)
        s.handle(.staged, at: sec(5), settings: Settings())
        #expect(s.scene == .nowRacing)
        #expect(s.manualHold == false)
    }

    @Test(arguments: everyScene.filter { $0 != .nowRacing })
    func unstagingReturnsToThePreviousScene(previous: DisplayScene) {
        var s = idle(previous, hold: true)
        s.handle(.staged, at: sec(5), settings: Settings())
        s.handle(.unstaged, at: sec(9), settings: Settings())
        #expect(s.scene == previous)
    }

    @Test func stagingTwiceStillRemembersTheSceneBeforeTheFirstStaging() {
        var s = idle(.upNext)
        s.handle(.staged, at: sec(1), settings: Settings())
        s.handle(.staged, at: sec(2), settings: Settings())
        s.handle(.unstaged, at: sec(3), settings: Settings())
        #expect(s.scene == .upNext)
    }

    @Test func unstagingWithNothingRememberedFallsBackToWelcome() {
        var s = idle(.nowRacing)
        s.handle(.unstaged, at: sec(1), settings: Settings())
        #expect(s.scene == .welcome)
    }

    @Test(arguments: everyScene.filter { $0 != .nowRacing })
    func unstagingDoesNothingWhenNowRacingIsNotShowing(scene: DisplayScene) {
        var s = idle(scene)
        s.handle(.unstaged, at: sec(1), settings: Settings())
        #expect(s.scene == scene)
    }

    @Test func unstagingKeepsAScenePickedAfterStaging() {
        var s = idle(.upNext)
        s.handle(.staged, at: sec(1), settings: Settings())
        s.handle(.picked(.standings(.open)), at: sec(2), settings: Settings())
        s.handle(.unstaged, at: sec(3), settings: Settings())
        #expect(s.scene == .standings(.open))
        #expect(s.manualHold)
    }

    @Test func unstagingKeepsNowRacingThatTheOperatorPicked() {
        var s = idle(.welcome)
        s.handle(.picked(.nowRacing), at: sec(1), settings: Settings())
        s.handle(.unstaged, at: sec(2), settings: Settings())
        #expect(s.scene == .nowRacing)
    }

    @Test func nowRacingHoldsUntilTheHeatIsUnstaged() {
        var s = idle()
        s.handle(.staged, at: sec(0), settings: Settings())
        s.advance(to: sec(86_400), settings: Settings(), standingsRows: 40)
        #expect(s.scene == .nowRacing)
        #expect(s.nextChange(settings: Settings(), standingsRows: 40) == nil)
    }
}

struct DisplayAcceptSequenceTests {
    @Test func acceptingShowsHeatResultThenStandingsThenUpNext() {
        var s = accepted(at: sec(100))
        #expect(s.scene == .heatResult)
        s.advance(to: us(119_999_999), settings: Settings(), standingsRows: 8)
        #expect(s.scene == .heatResult)
        s.advance(to: sec(120), settings: Settings(), standingsRows: 8)
        #expect(s.scene == .standings(.allLevels))
        s.advance(to: us(134_999_999), settings: Settings(), standingsRows: 8)
        #expect(s.scene == .standings(.allLevels))
        s.advance(to: sec(135), settings: Settings(), standingsRows: 8)
        #expect(s.scene == .upNext)
        s.advance(to: sec(100_000), settings: Settings(), standingsRows: 8)
        #expect(s.scene == .upNext)
        #expect(s.nextChange(settings: Settings(), standingsRows: 8) == nil)
    }

    @Test func theTimesComeFromSettings() {
        let custom = settings(result: 5, standings: 3)
        var s = accepted(at: sec(0), settings: custom)
        s.advance(to: sec(4), settings: custom, standingsRows: 5)
        #expect(s.scene == .heatResult)
        s.advance(to: sec(5), settings: custom, standingsRows: 5)
        #expect(s.scene == .standings(.allLevels))
        s.advance(to: sec(8), settings: custom, standingsRows: 5)
        #expect(s.scene == .upNext)
    }

    @Test func aLateTickLandsOnTheSceneThatIsDueAndKeepsTheOriginalSchedule() {
        var s = accepted(at: sec(100))
        s.advance(to: sec(500), settings: Settings(), standingsRows: 8)
        #expect(s.scene == .upNext)
        var t = accepted(at: sec(100))
        t.advance(to: sec(130), settings: Settings(), standingsRows: 8)
        #expect(t.scene == .standings(.allLevels))
        #expect(t.nextChange(settings: Settings(), standingsRows: 8) == sec(135))
    }

    @Test func nextChangeNamesTheEndOfTheCurrentPhase() {
        var s = accepted(at: sec(100))
        #expect(s.nextChange(settings: Settings(), standingsRows: 8) == sec(120))
        s.advance(to: sec(120), settings: Settings(), standingsRows: 8)
        #expect(s.nextChange(settings: Settings(), standingsRows: 8) == sec(135))
    }

    @Test(arguments: [(11, 16), (25, 24), (10, 15), (0, 15), (80, 64)])
    func standingsStaysForOneFullPass(rows: Int, expectedSeconds: Int64) {
        var s = accepted(at: sec(0), settings: settings(result: 20, standings: 15))
        s.advance(to: sec(20), settings: Settings(), standingsRows: rows)
        #expect(s.nextChange(settings: Settings(), standingsRows: rows) == sec(20 + expectedSeconds))
        s.advance(to: sec(20 + expectedSeconds - 1), settings: Settings(), standingsRows: rows)
        #expect(s.scene == .standings(.allLevels))
        s.advance(to: sec(20 + expectedSeconds), settings: Settings(), standingsRows: rows)
        #expect(s.scene == .upNext)
    }

    @Test func aLongPassBeatsTheSettingButAShortPassDoesNot() {
        let long = settings(standings: 40)
        var s = accepted(at: sec(0), settings: long)
        s.advance(to: sec(20), settings: long, standingsRows: 25)
        #expect(s.nextChange(settings: long, standingsRows: 25) == sec(60))
    }

    @Test func topNShortensThePass() {
        let top = settings(topN: 10)
        var s = accepted(at: sec(0), settings: top)
        s.advance(to: sec(20), settings: top, standingsRows: 60)
        #expect(s.nextChange(settings: top, standingsRows: 60) == sec(35))
    }

    @Test func extremeSettingsDoNotOverflow() {
        let huge = settings(result: Int.max, standings: Int.max)
        var s = accepted(at: sec(1), settings: huge)
        s.advance(to: sec(1_000_000), settings: huge, standingsRows: 100)
        #expect(s.scene == .heatResult)
        #expect(s.nextChange(settings: huge, standingsRows: 100) != nil)
    }

    @Test func aZeroSecondResultMovesStraightOn() {
        let none = settings(result: 0, standings: 0)
        var s = accepted(at: sec(10), settings: none)
        s.advance(to: sec(10), settings: none, standingsRows: 5)
        #expect(s.scene == .upNext)
    }

    @Test(arguments: everyScene)
    func acceptingWithAutoShowOffChangesNothing(from scene: DisplayScene) {
        var s = idle(scene, hold: true)
        s.handle(.accepted(raced: .level(hawks)), at: sec(5), settings: settings(auto: false))
        #expect(s.scene == scene)
        #expect(s.manualHold)
        s.advance(to: sec(500), settings: settings(auto: false), standingsRows: 20)
        #expect(s.scene == scene)
    }

    @Test(arguments: everyScene)
    func acceptingReplacesAnyPickedScene(from scene: DisplayScene) {
        var s = idle(scene, hold: true)
        s.handle(.accepted(raced: .level(hawks)), at: sec(5), settings: Settings())
        #expect(s.scene == .heatResult)
        #expect(s.manualHold == false)
    }

    @Test func acceptingAgainRestartsTheSequence() {
        var s = accepted(at: sec(0))
        s.advance(to: sec(25), settings: Settings(), standingsRows: 8)
        s.handle(.accepted(raced: .level(hawks)), at: sec(30), settings: Settings())
        #expect(s.scene == .heatResult)
        #expect(s.nextChange(settings: Settings(), standingsRows: 8) == sec(50))
    }

    @Test(arguments: [DisplayScene.heatResult, .standings(.allLevels)])
    func stagingDuringTheSequenceCutsInAndEndsIt(phase: DisplayScene) {
        var s = accepted(at: sec(0))
        s.advance(to: phase == .heatResult ? sec(5) : sec(25), settings: Settings(), standingsRows: 8)
        #expect(s.scene == phase)
        s.handle(.staged, at: sec(26), settings: Settings())
        #expect(s.scene == .nowRacing)
        s.advance(to: sec(500), settings: Settings(), standingsRows: 8)
        #expect(s.scene == .nowRacing)
    }

    @Test func unstagingDuringTheSequenceResumesThePhaseForItsFullTime() {
        var s = accepted(at: sec(0))
        s.advance(to: sec(25), settings: Settings(), standingsRows: 8)
        s.handle(.staged, at: sec(26), settings: Settings())
        s.handle(.unstaged, at: sec(40), settings: Settings())
        #expect(s.scene == .standings(.allLevels))
        #expect(s.nextChange(settings: Settings(), standingsRows: 8) == sec(55))
        s.advance(to: sec(55), settings: Settings(), standingsRows: 8)
        #expect(s.scene == .upNext)
    }

    @Test(arguments: Grouping.allCases)
    func automaticStandingsFollowTheGroupingForALevelHeat(grouping: Grouping) {
        let config = settings(grouping: grouping)
        var s = accepted(.level(hawks), at: sec(0), settings: config)
        s.advance(to: sec(20), settings: config, standingsRows: 8)
        #expect(s.scene == .standings(grouping == .mixed ? .allLevels : .level(hawks)))
    }

    @Test(arguments: Grouping.allCases)
    func openAndChampionHeatsKeepTheirOwnStandings(grouping: Grouping) {
        let config = settings(grouping: grouping)
        for group in [DisplayGroup.open, .champion] {
            var s = accepted(group, at: sec(0), settings: config)
            s.advance(to: sec(20), settings: config, standingsRows: 8)
            #expect(s.scene == .standings(group))
        }
    }
}

struct DisplayPickTests {
    @Test(arguments: everyScene)
    func aPickedSceneHoldsAgainstTheClock(scene: DisplayScene) {
        var s = idle()
        s.handle(.picked(scene), at: sec(0), settings: Settings())
        #expect(s.scene == scene)
        #expect(s.manualHold)
        s.advance(to: sec(86_400), settings: Settings(), standingsRows: 40)
        #expect(s.scene == scene)
        #expect(s.nextChange(settings: Settings(), standingsRows: 40) == nil)
    }

    @Test func pickingDuringTheSequenceCancelsIt() {
        var s = accepted(at: sec(0))
        s.handle(.picked(.podium(.open)), at: sec(5), settings: Settings())
        s.advance(to: sec(500), settings: Settings(), standingsRows: 8)
        #expect(s.scene == .podium(.open))
    }

    @Test func aRestoredHeldSceneStaysPut() {
        var held = SceneSequencer(scene: .heatResult, manualHold: true, since: sec(0))
        held.advance(to: sec(500), settings: Settings(), standingsRows: 8)
        #expect(held.scene == .heatResult)
    }

    @Test(arguments: [DisplayScene.heatResult, .standings(.allLevels), .upNext])
    func aRestoredUnheldSceneRestartsNoSequence(scene: DisplayScene) {
        var s = SceneSequencer(scene: scene, manualHold: false, since: sec(0))
        s.advance(to: sec(500), settings: Settings(), standingsRows: 8)
        #expect(s.scene == scene)
        #expect(s.nextChange(settings: Settings(), standingsRows: 8) == nil)
    }

    @Test func stagingOverAPickedNowRacingRemembersItAndItsHold() {
        var s = idle(.welcome)
        s.handle(.picked(.nowRacing), at: sec(1), settings: Settings())
        s.handle(.staged, at: sec(2), settings: Settings())
        #expect(s.manualHold == false)
        s.handle(.unstaged, at: sec(3), settings: Settings())
        #expect(s.scene == .nowRacing)
        #expect(s.manualHold)
        s.handle(.unstaged, at: sec(4), settings: Settings())
        #expect(s.scene == .nowRacing)
    }

    @Test func aRestoredPickedNowRacingSurvivesStagingAndUnstaging() {
        var s = SceneSequencer(scene: .nowRacing, manualHold: true, since: sec(0))
        s.handle(.staged, at: sec(1), settings: Settings())
        s.handle(.unstaged, at: sec(2), settings: Settings())
        #expect(s.scene == .nowRacing)
        #expect(s.manualHold)
    }
}

struct DisplayStandingsPagingTests {
    @Test func theCurrentPageAdvancesEveryEightSecondsAndWraps() {
        var s = idle()
        s.handle(.picked(.standings(.allLevels)), at: sec(100), settings: Settings())
        let page: (DisplayInstant) -> Int = {
            s.standingsPage(at: $0, settings: Settings(), standingsRows: 25)
        }
        #expect(page(sec(100)) == 0)
        #expect(page(us(107_999_999)) == 0)
        #expect(page(sec(108)) == 1)
        #expect(page(sec(116)) == 2)
        #expect(page(sec(124)) == 0)
    }

    @Test func pagingFollowsTopN() {
        var s = idle()
        s.handle(.picked(.standings(.allLevels)), at: sec(0), settings: Settings())
        let top = settings(topN: 10)
        #expect(s.standingsPage(at: sec(9), settings: top, standingsRows: 25) == 0)
    }

    @Test func aTimeBeforeTheSceneStartedIsPageZero() {
        var s = idle()
        s.handle(.picked(.standings(.allLevels)), at: sec(100), settings: Settings())
        #expect(s.standingsPage(at: sec(50), settings: Settings(), standingsRows: 25) == 0)
    }

    @Test func pagingInTheAutomaticSequenceStartsWhenStandingsAppear() {
        var s = accepted(at: sec(0))
        s.advance(to: sec(28), settings: Settings(), standingsRows: 25)
        #expect(s.standingsPage(at: sec(27), settings: Settings(), standingsRows: 25) == 0)
        #expect(s.standingsPage(at: sec(28), settings: Settings(), standingsRows: 25) == 1)
    }
}

struct DisplayTieAwarePagingTests {
    private let tiedAtTheCut = Array(repeating: 1, count: 11)

    @Test func standingsStayForAFullPassOverTheTiedRows() {
        var s = accepted(settings: settings(standings: 15, topN: 1))
        s.advance(to: sec(120), settings: settings(standings: 15, topN: 1), standingsPlaces: tiedAtTheCut)
        #expect(s.scene == .standings(.allLevels))
        #expect(s.nextChange(settings: settings(standings: 15, topN: 1), standingsPlaces: tiedAtTheCut) == sec(136))
    }

    @Test func pageFollowsTheTieAwareCount() {
        var s = accepted(settings: settings(standings: 15, topN: 1))
        s.advance(to: sec(120), settings: settings(standings: 15, topN: 1), standingsPlaces: tiedAtTheCut)
        #expect(s.standingsPage(at: sec(128), settings: settings(topN: 1), standingsPlaces: tiedAtTheCut) == 1)
        #expect(s.standingsPage(at: sec(136), settings: settings(topN: 1), standingsPlaces: tiedAtTheCut) == 0)
    }
}
