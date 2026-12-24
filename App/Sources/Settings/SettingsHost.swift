import DerbyEngine
import SwiftUI

struct SettingsHost: View {
    let engine: RaceEngine?

    var body: some View {
        if let engine {
            SettingsScreen(engine: engine).id(ObjectIdentifier(engine))
        } else {
            PlaceholderScreen(screen: .settings)
        }
    }
}
