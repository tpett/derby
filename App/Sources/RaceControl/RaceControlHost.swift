import DerbyEngine
import SwiftUI

struct RaceControlHost: View {
    let engine: RaceEngine?
    var display: PublicDisplayController?
    var projector: ProjectorHost?

    private struct Identity: Hashable {
        var engine: ObjectIdentifier
        var display: ObjectIdentifier?
    }

    var body: some View {
        if let engine {
            RaceControlScreen(engine: engine, display: display, projector: projector)
                .id(Identity(engine: ObjectIdentifier(engine), display: display.map(ObjectIdentifier.init)))
        } else {
            PlaceholderScreen(screen: .raceControl)
        }
    }
}
