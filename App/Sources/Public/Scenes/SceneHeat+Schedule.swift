import DerbyEngine

extension SceneHeat {
    init(_ heat: ScheduledHeat) {
        self.init(
            id: heat.id, stage: heat.stage, kind: heat.kind, sequence: heat.sequence, status: heat.status,
            lanes: heat.lanes)
    }
}
