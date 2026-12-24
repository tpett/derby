import AppKit
import DerbyCore
import DerbyEngine
import SwiftUI

/// Builds each public scene from a snapshot. Nothing here can reach the engine's commands.
@MainActor
struct PublicSceneFactory {
    let snapshot: EngineSnapshot
    let photos: any PhotoProvider
    let logo: NSImage?

    private var data: PublicSnapshotData { PublicSnapshotData(snapshot) }
    private var title: String { snapshot.event.title }
    private var troopLine: String? { snapshot.event.troopLine }
    private var showPhotos: Bool { snapshot.settings.showPhotos }

    func welcome(slideshowSeed: UInt64, startedAt: Date) -> some View {
        let model = WelcomeModel.make(
            title: title, troopLine: troopLine, times: snapshot.event.welcomeTimes,
            entries: snapshot.roster, showPhotos: showPhotos, photos: photos)
        let captions = Dictionary(
            snapshot.roster.map { ($0.id, WelcomeModel.caption(for: $0)) }, uniquingKeysWith: { first, _ in first })
        return WelcomeScene(
            model: model, logo: logo, photos: photos, captions: captions, slideshowSeed: slideshowSeed,
            startedAt: startedAt)
    }

    func nowRacing(heat: SceneHeat) -> some View {
        let model = NowRacingModel.make(
            heat: heat, heats: data.sceneHeats, entries: snapshot.roster, levels: snapshot.levels,
            laneCount: snapshot.settings.laneCount, reverseLaneOrder: snapshot.reverseLaneOrder,
            hasTimerResult: data.hasTimerResult(heat: heat.id), showPhotos: showPhotos, photos: photos)
        return NowRacingScene(model: model, title: title, troopLine: troopLine, logo: logo, photos: photos)
    }

    func upNext() -> some View {
        let model = UpNextModel.make(
            heats: data.sceneHeats, entries: snapshot.roster, laneCount: snapshot.settings.laneCount,
            showPhotos: showPhotos, photos: photos)
        return UpNextScene(model: model, title: title, troopLine: troopLine, logo: logo, photos: photos)
    }

    func heatResult(heat: ScheduledHeat) -> some View {
        let byID = Dictionary(snapshot.roster.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let lanes = snapshot.runs.filter { $0.heatID == heat.id && $0.isAccepted }.compactMap { run in
            byID[run.entry].map {
                HeatResultLane(lane: run.lane, car: PodiumCar(entry: $0), timeUs: run.timeUs, outcome: run.outcome)
            }
        }
        return HeatResultScene(
            model: HeatResultModel.make(stage: heat.stage, number: heat.sequence, lanes: lanes), title: title,
            troopLine: troopLine, logo: logo, showPhotos: showPhotos, photos: photos)
    }

    func standings(group: DisplayGroup, page: Int) -> some View {
        let progress = data.progress(for: group)
        let model = StandingsModel.make(
            StandingsInput(
                group: group, standings: data.standings(for: group), entries: snapshot.roster,
                levelNames: data.levelNames, runs: data.runs, heats: data.coreHeats,
                dropSlowest: snapshot.settings.dropSlowest, topN: snapshot.settings.standingsTopN,
                heatsComplete: progress.complete, heatsTotal: progress.total, page: page))
        return StandingsScene(model: model, title: title, troopLine: troopLine, logo: logo)
    }

    func podium(group: PodiumGroup, reveal: PodiumReveal) -> some View {
        PodiumScene(
            heading: PodiumHeading.resolve(group: PublicSnapshotData.displayGroup(group), levelNames: data.levelNames),
            steps: data.podiumSteps(for: group), reveal: reveal, title: title, troopLine: troopLine, logo: logo,
            showPhotos: showPhotos, photos: photos)
    }

    func designAwards(group: DesignAwardGroup, onKey: @escaping (DesignAwardsPager.Key) -> Void) -> some View {
        let cars = Dictionary(
            snapshot.roster.map { ($0.id, PodiumCar(entry: $0)) }, uniquingKeysWith: { first, _ in first })
        return DesignAwardsScene(
            group: group, carsByEntry: cars, title: title, troopLine: troopLine, logo: logo,
            showPhotos: showPhotos, photos: photos, onKey: onKey)
    }

    /// A scene with nothing to show yet reads as Welcome, so the audience never sees an empty frame.
    @ViewBuilder
    func scene(for controller: PublicDisplayController) -> some View {
        let welcome = welcome(slideshowSeed: controller.slideshowSeed, startedAt: controller.startedAt)
        switch controller.scene {
        case .welcome:
            welcome
        case .nowRacing:
            if let heat = data.nowRacingHeat { nowRacing(heat: heat) } else { welcome }
        case .heatResult:
            if let id = controller.resultHeat ?? data.latestAcceptedHeat,
                let heat = snapshot.schedule.heats.first(where: { $0.id == id })
            {
                heatResult(heat: heat)
            } else {
                welcome
            }
        case .upNext:
            upNext()
        case .standings(let group):
            standings(group: group, page: controller.standingsPage)
        case .podium(let group):
            if let reveal = controller.reveal { podium(group: group, reveal: reveal) } else { welcome }
        case .designAwards:
            if let group = controller.pager?.current {
                designAwards(group: group) { _ = controller.handle($0) }
            } else {
                welcome
            }
        }
    }
}
