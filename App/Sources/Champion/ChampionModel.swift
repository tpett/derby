import DerbyCore
import DerbyEngine
import Observation

@MainActor
@Observable
final class ChampionModel {
    struct Message: Equatable {
        var text: String
        var isError: Bool
    }

    static let disabled = "Turn on the champion race in Event Settings."
    static let stale =
        "The standings changed while you were deciding. Build the champion race again to review the new list."

    let engine: RaceEngine
    private(set) var message: Message?
    private(set) var confirmation: ChampionConfirmation?
    private var pending: ChampionProposal?

    init(engine: RaceEngine) { self.engine = engine }

    private var snapshot: EngineSnapshot { engine.snapshot }
    private var champion: ChampionSnapshot { snapshot.champion }
    private var championHeats: [ScheduledHeat] {
        snapshot.schedule.heats.filter { $0.stage == .champion }
    }

    var buildLabel: String { champion.isBuilt ? "Rebuild champion race" : "Build champion race" }

    var buildBlocker: String? {
        if !champion.isEnabled { return Self.disabled }
        if championHeats.contains(where: { $0.status.isActive }) {
            return ScheduleModel.heatInProgress
        }
        if champion.selection.finalists.isEmpty {
            return SettingsMessages.message(for: .championHasNoFinalists, levelName: nil)
        }
        return nil
    }

    var hasFinalists: Bool { !champion.selection.finalists.isEmpty }

    var finalistText: String {
        hasFinalists ? champion.selection.finalistCount.count("finalist") : "No finalists yet"
    }

    var heatText: String { champion.heatCount.count("heat") }

    var smallFinalWarning: String? { preview.smallFinalWarning }

    var finalistBanner: ChampionFinalistBanner? {
        ChampionFinalistBanner.make(change: champion.finalistChange, roster: snapshot.roster)
    }

    private var preview: ChampionConfirmation {
        ChampionConfirmation.make(
            selection: champion.selection, levels: snapshot.levels,
            laneCount: snapshot.settings.laneCount)
    }

    func requestBuild() {
        if let blocker = buildBlocker {
            message = Message(text: blocker, isError: true)
            return
        }
        do {
            switch try engine.buildChampionRace() {
            case .built(let build):
                built(build)
            case .needsConfirmation(let proposal):
                pending = proposal
                confirmation = ChampionConfirmation.make(
                    selection: proposal.selection, levels: snapshot.levels,
                    laneCount: snapshot.settings.laneCount,
                    deleting: proposal.heatsToDelete.count, voiding: proposal.heatsToVoid.count)
                message = nil
            }
        } catch {
            fail(error)
        }
    }

    func confirm() {
        guard let proposal = pending else { return }
        cancel()
        do {
            built(try engine.confirm(proposal))
        } catch EngineError.staleProposal {
            message = Message(text: Self.stale, isError: true)
        } catch {
            fail(error)
        }
    }

    func cancel() {
        pending = nil
        confirmation = nil
    }

    private func built(_ build: ChampionBuild) {
        message = Message(
            text: "Built the champion race: \(build.heatIDs.count.count("heat")).", isError: false)
    }

    private func fail(_ error: Error) {
        let text =
            (error as? EngineError).map { SettingsMessages.message(for: $0, levelName: nil) }
            ?? "Something went wrong: \(error.localizedDescription)"
        message = Message(text: text, isError: true)
    }
}
