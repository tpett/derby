import DerbyEngine
import SwiftUI

struct RaceControlHost: View {
    let engine: RaceEngine?

    var body: some View {
        if let engine {
            RaceControlScreen(engine: engine).id(ObjectIdentifier(engine))
        } else {
            PlaceholderScreen(screen: .raceControl)
        }
    }
}
