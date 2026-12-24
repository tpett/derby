import DerbyCore
import DerbyStore

extension DisplayStateSnapshot {
    /// Welcome when the stored scene is not one this version writes.
    public var displayScene: DisplayScene {
        DisplayScene(storedName: scene, parameters: sceneParameters) ?? .welcome
    }
}

extension RaceEngine {
    /// Stores the scene the public window shows, so it survives a reopen. Writes nothing when
    /// the stored scene and hold already match.
    public func setDisplayScene(_ scene: DisplayScene, manualHold: Bool) throws {
        let storage = scene.storage
        try execute("set-display-scene") { tx in
            let record = try tx.displayStateRecord()
            var changes: [FieldChange] = []
            if record.scene != storage.name {
                changes.append(FieldChange(field: "scene", old: record.scene, new: storage.name))
            }
            if record.sceneParameters != storage.parameters {
                changes.append(
                    FieldChange(
                        field: "scene_parameters", old: record.sceneParameters,
                        new: storage.parameters))
            }
            if record.manualHold != manualHold {
                changes.append(
                    FieldChange(
                        field: "manual_hold", old: record.manualHold ? "1" : "0",
                        new: manualHold ? "1" : "0"))
            }
            guard !changes.isEmpty else { return }
            var updated = record
            updated.scene = storage.name
            updated.sceneParameters = storage.parameters
            updated.manualHold = manualHold
            try tx.update(updated, changes: changes, reason: nil)
        }
    }
}
