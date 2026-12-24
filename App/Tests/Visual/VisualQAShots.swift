import DerbyCore
import DerbyEngine
import SwiftUI

@testable import DerbyApp

extension VisualQAScenario {
    private func management(_ screen: SidebarScreen, _ session: EventSession) -> some View {
        let navigation = AppNavigation()
        navigation.selection = screen
        return ManagementView(navigation: navigation, session: session)
    }

    func shots() -> [Shot] {
        managementShots() + sheetShots() + cameraShots() + publicShots()
    }

    private func managementShots() -> [Shot] {
        var shots: [Shot] = []
        let screens: [(String, SidebarScreen, Int)] = [
            ("admin-race-control", .raceControl, 2200), ("admin-roster", .roster, 2600),
            ("admin-schedule", .schedule, 2300), ("admin-judging", .judging, 1100),
            ("admin-timer", .timerDisplay, 1100), ("admin-event-settings", .settings, 2300),
        ]
        for (name, screen, tall) in screens {
            shots.append(Shot(name, width: 1440, height: 900, management(screen, midRace)))
            shots.append(Shot("\(name)-tall", width: 1440, height: CGFloat(tall), management(screen, midRace)))
        }
        shots.append(
            Shot(
                "admin-sidebar", width: 248, height: 900,
                EventSidebar(navigation: AppNavigation(), branding: midRace.branding)))
        shots.append(Shot("admin-race-control-finished", width: 1440, height: 2200, management(.raceControl, finished)))
        shots.append(Shot("admin-schedule-finished", width: 1440, height: 2300, management(.schedule, finished)))
        return shots
    }

    private func sheetShots() -> [Shot] {
        [
            Shot(
                "admin-welcome", width: 1440, height: 900, ManagementView(navigation: AppNavigation(), session: empty)),
            Shot("sheet-create-event", width: 520, height: 700, CreateEventView(session: empty)),
            Shot("sheet-restore-backup", width: 688, height: 640, RestoreBackupView(session: empty)),
            Shot(
                "sheet-audit-log", width: 760, height: 600,
                AuditView(provider: InMemoryAuditProvider(entries: audit))),
        ]
    }

    private func publicShots() -> [Shot] {
        let mid = PublicSceneData(engine: midEngine)
        let end = PublicSceneData(engine: finishedEngine)
        return [
            Shot("public-welcome", width: 1920, height: 1080, mid.welcome(showPhotos: true)),
            Shot("public-welcome-no-photos", width: 1920, height: 1080, mid.welcome(showPhotos: false)),
            Shot("public-now-racing", width: 1920, height: 1080, mid.nowRacing(showPhotos: true)),
            Shot("public-now-racing-no-photos", width: 1920, height: 1080, mid.nowRacing(showPhotos: false)),
            Shot("public-up-next", width: 1920, height: 1080, mid.upNext(showPhotos: true)),
            Shot("public-up-next-no-photos", width: 1920, height: 1080, mid.upNext(showPhotos: false)),
            Shot("public-heat-result", width: 1920, height: 1080, mid.heatResult(sequence: 6)),
            Shot("public-standings", width: 1920, height: 1080, mid.standings()),
            Shot("public-standings-final", width: 1920, height: 1080, end.standings()),
            Shot("public-podium", width: 1920, height: 1080, end.podium(level: 0)),
            Shot("public-podium-champion", width: 1920, height: 1080, end.championPodium()),
            Shot("public-design-awards", width: 1920, height: 1080, mid.designAwards()),
        ]
    }
}

@MainActor
struct PublicSceneData {
    let engine: RaceEngine

    private var snapshot: EngineSnapshot { engine.snapshot }
    private var photos: SyntheticPhotos { SyntheticPhotos(entries: snapshot.roster.map(\.id)) }
    private var sceneHeats: [SceneHeat] { snapshot.schedule.heats.map(SceneHeat.init) }
    private var levelNames: [LevelID: String] {
        Dictionary(uniqueKeysWithValues: snapshot.levels.compactMap { level in level.id.map { ($0, level.name) } })
    }
    private var sortedLevels: [Level] {
        snapshot.levels.filter(\.enabled).sorted { $0.sortOrder < $1.sortOrder }
    }

    private var runs: [Run] {
        snapshot.runs.map {
            Run(
                heatID: $0.heatID, attempt: $0.attempt, lane: $0.lane, entryID: $0.entry,
                timeUs: $0.timeUs, outcome: $0.outcome, acceptedAt: $0.isAccepted ? 1 : nil)
        }
    }

    private var coreHeats: [Heat] {
        let raced = Set(runs.filter { $0.acceptedAt != nil }.map(\.heatID))
        return snapshot.schedule.heats.map {
            Heat(
                id: $0.id, stage: $0.stage, kind: $0.kind, sequence: $0.sequence, counts: $0.counts,
                status: $0.status, hasAcceptedRuns: raced.contains($0.id))
        }
    }

    func welcome(showPhotos: Bool) -> some View {
        let provider = showPhotos ? photos : SyntheticPhotos(entries: [])
        let model = WelcomeModel.make(
            title: snapshot.event.title, troopLine: snapshot.event.troopLine,
            times: snapshot.event.welcomeTimes, entries: snapshot.roster, showPhotos: true, photos: provider)
        let captions = Dictionary(
            uniqueKeysWithValues: snapshot.roster.map { ($0.id, WelcomeModel.caption(for: $0)) })
        return WelcomeScene(
            model: model, logo: nil, photos: provider, captions: captions, slideshowSeed: 1, startedAt: Date())
    }

    func nowRacing(showPhotos: Bool) -> some View {
        let provider = showPhotos ? photos : SyntheticPhotos(entries: [])
        let heat = sceneHeats.first { $0.status != .queued && $0.status != .done } ?? sceneHeats[0]
        let model = NowRacingModel.make(
            heat: heat, heats: sceneHeats, entries: snapshot.roster, levels: snapshot.levels,
            laneCount: snapshot.settings.laneCount, reverseLaneOrder: snapshot.reverseLaneOrder,
            hasTimerResult: false, showPhotos: true, photos: provider)
        return NowRacingScene(
            model: model, title: snapshot.event.title, troopLine: snapshot.event.troopLine, logo: nil,
            photos: provider)
    }

    func upNext(showPhotos: Bool) -> some View {
        let provider = showPhotos ? photos : SyntheticPhotos(entries: [])
        let model = UpNextModel.make(
            heats: sceneHeats, entries: snapshot.roster, laneCount: snapshot.settings.laneCount,
            showPhotos: true, photos: provider)
        return UpNextScene(
            model: model, title: snapshot.event.title, troopLine: snapshot.event.troopLine, logo: nil,
            photos: provider)
    }

    func heatResult(sequence: Int) -> some View {
        let heat = snapshot.schedule.heats.first { $0.stage == .main && $0.sequence == sequence }!
        let byID = Dictionary(uniqueKeysWithValues: snapshot.roster.map { ($0.id, $0) })
        let lanes = snapshot.runs.filter { $0.heatID == heat.id && $0.isAccepted }.map {
            HeatResultLane(
                lane: $0.lane, car: PodiumCar(entry: byID[$0.entry]!), timeUs: $0.timeUs, outcome: $0.outcome)
        }
        return HeatResultScene(
            model: HeatResultModel.make(stage: heat.stage, number: heat.sequence, lanes: lanes),
            title: snapshot.event.title, troopLine: snapshot.event.troopLine, logo: nil, showPhotos: true,
            photos: photos)
    }

    func standings() -> some View {
        let standings = Ranking.standings(
            group: .allLevels, entries: snapshot.roster, runs: runs, heats: coreHeats,
            settings: snapshot.settings)
        let done = snapshot.schedule.heats.filter { $0.stage == .main && $0.status == .done }.count
        let total = snapshot.schedule.heats.filter { $0.stage == .main && $0.status != .voided }.count
        return StandingsScene(
            model: StandingsModel.make(
                StandingsInput(
                    group: .allLevels, standings: standings, entries: snapshot.roster, levelNames: levelNames,
                    runs: runs, heats: coreHeats, dropSlowest: snapshot.settings.dropSlowest, topN: nil,
                    heatsComplete: done, heatsTotal: total, page: 0)),
            title: snapshot.event.title, troopLine: snapshot.event.troopLine, logo: nil)
    }

    func podium(level index: Int) -> some View {
        let level = sortedLevels[index]
        let standings = Ranking.standings(
            group: .level(level.id!), entries: snapshot.roster, runs: runs, heats: coreHeats,
            settings: snapshot.settings)
        return podium(group: .level(level.id!), standings: standings)
    }

    func championPodium() -> some View {
        let none = Ranking.standings(
            group: .open, entries: [], runs: [], heats: [], settings: snapshot.settings)
        return podium(group: .champion, standings: snapshot.champion.standings ?? none)
    }

    private func podium(group: PodiumGroup, standings: Standings) -> some View {
        let steps = PodiumModel.steps(
            standings: standings, entries: snapshot.roster, awardsPerLevel: snapshot.settings.awardsPerLevel)
        var reveal = PodiumReveal(group: group, steps: steps)
        while reveal.revealNext() {}
        let display: DisplayGroup =
            switch group {
            case .level(let id): .level(id)
            case .open: .open
            case .champion: .champion
            }
        return PodiumScene(
            heading: PodiumHeading.resolve(group: display, levelNames: levelNames), steps: steps,
            reveal: reveal, title: snapshot.event.title, troopLine: snapshot.event.troopLine, logo: nil,
            showPhotos: true, photos: photos)
    }

    func designAwards() -> some View {
        let groups = DesignAwardGroups.groups(report: snapshot.judging.report)
        let group = groups.first { $0.awards.count == 4 } ?? groups[0]
        let byID = Dictionary(uniqueKeysWithValues: snapshot.roster.map { ($0.id, PodiumCar(entry: $0)) })
        return DesignAwardsScene(
            group: group, carsByEntry: byID, title: snapshot.event.title, troopLine: snapshot.event.troopLine,
            logo: nil, showPhotos: true, photos: photos, onKey: { _ in })
    }
}

@MainActor
extension VisualQAScenario {
    func cameraShots() -> [Shot] {
        func sheet(_ provider: FakeCaptureProvider, message: String? = nil) -> some View {
            let model = CameraSheetModel(provider: provider) { _ in message }
            let backdrop = LinearGradient(
                colors: [Theme.color(.photoA), Theme.color(.sky)], startPoint: .top, endPoint: .bottom)
            return CameraSheetView(
                model: model, onChooseFile: {}, onOpenSystemSettings: {}, preview: { backdrop })
        }
        return [
            Shot(
                "sheet-camera-live", width: 608, height: 640,
                sheet(
                    FakeCaptureProvider(cameras: [
                        FakeCaptureProvider.builtIn, FakeCaptureProvider.usb, FakeCaptureProvider.phone,
                    ]))),
            Shot("sheet-camera-denied", width: 608, height: 640, sheet(FakeCaptureProvider(authorization: .denied))),
            Shot("sheet-camera-none", width: 608, height: 640, sheet(FakeCaptureProvider(cameras: []))),
        ]
    }
}
