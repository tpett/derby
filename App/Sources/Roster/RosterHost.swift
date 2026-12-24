import DerbyEngine
import SwiftUI

struct RosterHost: View {
    let engine: RaceEngine?
    let navigation: AppNavigation

    var body: some View {
        if let engine {
            RosterScreen(engine: engine, navigation: navigation).id(ObjectIdentifier(engine))
        } else {
            PlaceholderScreen(screen: .roster)
        }
    }
}
