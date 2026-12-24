import DerbyEngine

struct InterruptedHeatNotice: Equatable {
    let title: String
    let detail: String

    init(recovery: InterruptedHeatRecovery, heatName: String) {
        title = "\(heatName) was interrupted"
        detail =
            recovery.hadPendingResult
            ? "Derby closed while this heat was in progress. It is staged again and the times the timer "
                + "sent are kept: accept them, or re-run the heat."
            : "Derby closed while this heat was in progress. It is staged again with no times saved: "
                + "run it again."
    }
}

extension RaceControlModel {
    var interruptedHeatNotice: InterruptedHeatNotice? {
        guard let recovery = engine.interruptedHeatRecovery else { return nil }
        let heat = snapshot.schedule.heats.first { Int64($0.id) == recovery.heatID }
        return InterruptedHeatNotice(
            recovery: recovery, heatName: heat.map { name(of: $0).title } ?? "A heat")
    }
}
