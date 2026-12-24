import DerbyCore
import DerbyEngine
import DerbyTimer
import SwiftUI

@testable import DerbyApp

extension VisualQAScenario {
    private func management(_ screen: SidebarScreen, _ session: EventSession) -> some View {
        let navigation = AppNavigation()
        navigation.selection = screen
        return ManagementView(navigation: navigation, session: session, projector: openProjector())
    }

    private func openProjector() -> ProjectorHost {
        let screens = [
            ProjectorScreen(
                uuid: "A", name: "Built-in Retina Display", frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                isMain: true),
            ProjectorScreen(
                uuid: "B", name: "Epson projector", frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080),
                isMain: false),
        ]
        let host = ProjectorHost(
            environment: FakeEnvironment(screens), store: ProjectorDisplayStore(storage: MemoryProjectorStorage()),
            sleep: FakeSleep(), driver: FakeDriver())
        host.open()
        return host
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
            Shot("window-help", width: 720, height: 900, HelpView()),
            Shot("sheet-create-event", width: 520, height: 700, CreateEventView(session: empty)),
            Shot(
                "card-interrupted-heat", width: 900, height: 190,
                InterruptedHeatCard(
                    notice: InterruptedHeatNotice(
                        recovery: InterruptedHeatRecovery(heatID: 7, hadPendingResult: true),
                        heatName: "Heat 7"),
                    dismiss: {}
                ).padding(20)),
            Shot("sheet-restore-backup", width: 688, height: 640, RestoreBackupView(session: empty)),
            Shot(
                "sheet-audit-log", width: 760, height: 600,
                AuditView(provider: InMemoryAuditProvider(entries: audit))),
            Shot(
                "print-check-in-sheet", width: 612, height: 792,
                CheckInSheetPageView(page: CheckInSheetPaginator.pages(engine: midEngine)[0])),
            Shot("sheet-timer-lab", width: 1240, height: 900, TimerLabView(model: labModel(custom: false))),
            Shot("sheet-timer-lab-custom", width: 1240, height: 3300, TimerLabView(model: labModel(custom: true))),
            Shot(
                "sheet-timer-lab-invalid-number", width: 1240, height: 3300,
                TimerLabView(model: labModel(custom: true, laneCount: "12x"))),
        ]
    }

    private func labModel(custom: Bool, laneCount: String? = nil) -> TimerLabModel {
        let store = TimerProfileStore(
            directory: root.appendingPathComponent("lab-profiles-\(custom)", isDirectory: true))
        let model = TimerLabModel(hub: midRace.timerHub!, store: store)
        model.inputFormat = .text
        if custom {
            model.select(BuiltInTimerProfiles.dtx000.id)
            model.duplicate()
            model.draft.name = "Borrowed track timer"
            if let laneCount {
                model.intText("laneMap.laneCount", Bindable(model).draft.laneMap.laneCount).wrappedValue = laneCount
            }
            model.pastedText = "1 3.0412 2 3.0977 3 3.1210 4 3.2055\\r\\n2 3.0001 1 3.1x2\\r\\n"
        } else {
            model.select(BuiltInTimerProfiles.fastTrack.id)
            model.pastedText = "A=3.041! B=3.098\" C=3.121# D=3.206$\\r\\nA=3.1x1! B=3.250\"\\r\\n"
        }
        model.usePastedText()
        return model
    }

    private static let airPlayScreen = ProjectorScreen(
        uuid: "C", name: "Travis's Apple TV", frame: CGRect(x: 1512, y: 0, width: 2560, height: 1080), isMain: false)

    private func publicWindow(testPattern: Bool) -> some View {
        let host = ProjectorHost(
            environment: FakeEnvironment([Self.airPlayScreen]),
            store: ProjectorDisplayStore(storage: MemoryProjectorStorage()), sleep: FakeSleep(), driver: FakeDriver())
        host.open()
        host.showsTestPattern = testPattern
        return PublicWindowRoot(host: host, session: midRace)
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
            Shot(
                "public-test-pattern", width: 1920, height: 1080,
                TestPatternView(laneCount: 4, screen: Self.airPlayScreen)),
            Shot("public-window-letterbox", width: 1280, height: 1024, publicWindow(testPattern: false)),
            Shot("public-window-test-pattern-wide", width: 2560, height: 1080, publicWindow(testPattern: true)),
        ]
    }
}

@MainActor
struct PublicSceneData {
    let engine: RaceEngine

    private var snapshot: EngineSnapshot { engine.snapshot }
    private var data: PublicSnapshotData { PublicSnapshotData(snapshot) }

    private func factory(showPhotos: Bool = true) -> PublicSceneFactory {
        PublicSceneFactory(
            snapshot: snapshot,
            photos: SyntheticPhotos(entries: showPhotos ? snapshot.roster.map(\.id) : []), logo: nil)
    }

    func welcome(showPhotos: Bool) -> some View {
        factory(showPhotos: showPhotos).welcome(slideshowSeed: 1, startedAt: Date())
    }

    func nowRacing(showPhotos: Bool) -> some View {
        factory(showPhotos: showPhotos).nowRacing(heat: data.nowRacingHeat!)
    }

    func upNext(showPhotos: Bool) -> some View {
        factory(showPhotos: showPhotos).upNext()
    }

    func heatResult(sequence: Int) -> some View {
        factory().heatResult(
            heat: snapshot.schedule.heats.first { $0.stage == .main && $0.sequence == sequence }!)
    }

    func standings() -> some View {
        factory().standings(group: .allLevels, page: 0)
    }

    func podium(level index: Int) -> some View {
        let level = snapshot.levels.filter(\.enabled).sorted { $0.sortOrder < $1.sortOrder }[index]
        return podium(group: .level(level.id!))
    }

    func championPodium() -> some View {
        podium(group: .champion)
    }

    private func podium(group: PodiumGroup) -> some View {
        var reveal = PodiumReveal(group: group, steps: data.podiumSteps(for: group))
        while reveal.revealNext() {}
        return factory().podium(group: group, reveal: reveal)
    }

    func designAwards() -> some View {
        let groups = data.designAwardGroups
        let group = groups.first { $0.awards.count == 4 } ?? groups[0]
        return factory().designAwards(group: group, onKey: { _ in })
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
