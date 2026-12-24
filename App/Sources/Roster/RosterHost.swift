import DerbyEngine
import SwiftUI

struct RosterHost: View {
    let engine: RaceEngine?

    var body: some View {
        if let engine {
            RosterScreen(engine: engine).id(ObjectIdentifier(engine))
        } else {
            PlaceholderScreen(screen: .roster)
        }
    }
}
