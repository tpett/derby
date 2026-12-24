import DerbyEngine
import SwiftUI

struct RaceControlHost: View {
    let engine: RaceEngine?
    var display: PublicDisplayController?
    var projector: ProjectorHost?

    var body: some View {
        if let engine {
            RaceControlScreen(engine: engine, display: display, projector: projector)
                .id(ObjectIdentifier(engine))
        } else {
            PlaceholderScreen(screen: .raceControl)
        }
    }
}
