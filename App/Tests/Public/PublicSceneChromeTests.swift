import AppKit
import DerbyCore
import SwiftUI
import XCTest

@testable import DerbyApp

@MainActor
final class PublicSceneChromeTests: XCTestCase {
    private let photos = InMemoryPhotoProvider()
    private let levelNames = [hawksLevel: "Hawks"]

    private func fittingSize<V: View>(_ view: V, width: Int) -> CGSize {
        NSHostingView(rootView: view.frame(width: CGFloat(width))).fittingSize
    }

    private func headerColorSample<V: View>(_ scene: V) async throws -> UInt32 {
        let image = try await SnapshotRenderer.render(scene, size: CGSize(width: 1920, height: 1080))
        let color = try XCTUnwrap(image.colorAt(x: 1000, y: 12)?.usingColorSpace(.sRGB))
        return UInt32(color.redComponent * 255 + 0.5) << 16 | UInt32(color.greenComponent * 255 + 0.5) << 8
            | UInt32(color.blueComponent * 255 + 0.5)
    }

    private func cars(_ count: Int) -> [Entry] {
        (1...count).map { car(Int64($0), name: "Racer Number \($0)", number: $0 + 10) }
    }

    private func standingsScene(cars entries: [Entry]) -> StandingsScene {
        let times = Dictionary(
            uniqueKeysWithValues: entries.map {
                ($0.id.rawValue, [3_000_000 + Int($0.id.rawValue) * 10_000, 3_100_000])
            })
        let ranked = standings(.level(hawksLevel), entries: entries, laneTimesUs: times)
        let model = StandingsModel.make(
            StandingsInput(
                group: .level(hawksLevel), standings: ranked, entries: entries, levelNames: levelNames, runs: [],
                heats: [], dropSlowest: false, topN: nil, heatsComplete: 7, heatsTotal: 24, page: 0))
        return StandingsScene(model: model, title: "Worthy Derby", troopLine: "Troop TX-2456", logo: nil)
    }

    private func heatResultScene() -> HeatResultScene {
        let lanes = cars(4).enumerated().map { index, entry in
            HeatResultLane(
                lane: index + 1, car: PodiumCar(entry: entry), timeUs: 3_040_000 + index * 9_000, outcome: .finished)
        }
        return HeatResultScene(
            model: HeatResultModel.make(stage: .main, number: 7, lanes: lanes), title: "Worthy Derby",
            troopLine: "Troop TX-2456", logo: nil, showPhotos: false, photos: photos)
    }

    private func podiumScene() -> PodiumScene {
        let steps = [podiumStep(1, cars: [1]), podiumStep(2, cars: [2]), podiumStep(3, cars: [3])]
        var reveal = PodiumReveal(group: .level(hawksLevel), steps: steps)
        while reveal.revealNext() {}
        return PodiumScene(
            heading: PodiumHeading.resolve(group: .level(hawksLevel), levelNames: levelNames), steps: steps,
            reveal: reveal, title: "Worthy Derby", troopLine: "Troop TX-2456", logo: nil, showPhotos: false,
            photos: photos)
    }

    private func designAwardsScene() -> DesignAwardsScene {
        let awards = DesignAward.allCases.enumerated().map {
            DecidedAward(title: $1.title, winner: EntryID(Int64($0 + 1)))
        }
        let group = DesignAwardGroup(
            level: .only(hawksLevel), bodyType: .only(.wood), label: "Hawks, Wood Block", awards: awards,
            undecidedCount: 0)
        let byID = Dictionary(uniqueKeysWithValues: cars(4).map { ($0.id, PodiumCar(entry: $0)) })
        return DesignAwardsScene(
            group: group, carsByEntry: byID, title: "Worthy Derby", troopLine: "Troop TX-2456", logo: nil,
            showPhotos: false, photos: photos, onKey: { _ in })
    }

    func testEveryResultScenePaintsTheSharedHeaderBand() async throws {
        let navy = ThemeToken.navy.hex
        let heatResult = try await headerColorSample(heatResultScene())
        let standings = try await headerColorSample(standingsScene(cars: cars(5)))
        let podium = try await headerColorSample(podiumScene())
        let designAwards = try await headerColorSample(designAwardsScene())
        XCTAssertEqual(heatResult, navy, "Heat Result")
        XCTAssertEqual(standings, navy, "Standings")
        XCTAssertEqual(podium, navy, "Podium")
        XCTAssertEqual(designAwards, navy, "Design Awards")
    }

    func testAFullStandingsPageFitsTheScreen() {
        let size = fittingSize(standingsScene(cars: cars(12)), width: 1920)
        XCTAssertLessThanOrEqual(size.height, 1080)
    }

    func testHeatResultTimeColumnFitsItsRow() {
        let winner = HeatResultRow(
            lane: 1, car: PodiumCar(entry: cars(1)[0]), place: 1, timeText: "3.0412", trailing: .winner)
        var runnerUp = winner
        runnerUp.place = 2
        runnerUp.trailing = .gap("+0.0132")
        for row in [winner, runnerUp] {
            let size = fittingSize(HeatResultTimeColumn(row: row), width: 400)
            XCTAssertLessThanOrEqual(size.height, CGFloat(HeatResultLayout.rowHeight), "\(row.trailing)")
        }
    }
}
