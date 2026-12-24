import SwiftUI

struct TimerHost: View {
    let hub: TimerHub?
    var ports: any SerialPortListing = DeviceDirectoryPorts()

    var body: some View {
        if let hub {
            TimerScreen(hub: hub, ports: ports).id(ObjectIdentifier(hub))
        } else {
            PlaceholderScreen(screen: .timerDisplay)
        }
    }
}
