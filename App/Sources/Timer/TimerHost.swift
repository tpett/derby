import SwiftUI

struct TimerHost: View {
    let hub: TimerHub?

    var body: some View {
        if let hub {
            TimerScreen(hub: hub).id(ObjectIdentifier(hub))
        } else {
            PlaceholderScreen(screen: .timerDisplay)
        }
    }
}
