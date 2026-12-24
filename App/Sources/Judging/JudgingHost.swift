import DerbyEngine
import SwiftUI

struct JudgingHost: View {
    let engine: RaceEngine?

    var body: some View {
        if let engine {
            JudgingScreen(engine: engine).id(ObjectIdentifier(engine))
        } else {
            PlaceholderScreen(screen: .judging)
        }
    }
}
