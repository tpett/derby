import DerbyEngine
import SwiftUI

struct ScheduleHost: View {
    let engine: RaceEngine?

    var body: some View {
        if let engine {
            ScheduleScreen(engine: engine).id(ObjectIdentifier(engine))
        } else {
            PlaceholderScreen(screen: .schedule)
        }
    }
}
