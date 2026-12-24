import DerbyEngine
import SwiftUI

struct TimerHost: View {
    let navigation: AppNavigation
    let hub: TimerHub?
    var ports: any SerialPortListing = DeviceDirectoryPorts()
    var engine: RaceEngine?
    var display: PublicDisplayController?
    var projector: ProjectorHost?

    private struct Identity: Hashable {
        var hub: ObjectIdentifier
        var display: ObjectIdentifier?
    }

    var body: some View {
        if let hub {
            TimerScreen(navigation: navigation, hub: hub, ports: ports, projector: panel)
                .id(Identity(hub: ObjectIdentifier(hub), display: display.map(ObjectIdentifier.init)))
        } else {
            PlaceholderScreen(screen: .timerDisplay)
        }
    }

    private var panel: ProjectorPanelModel? {
        engine.map { ProjectorPanelModel(engine: $0, display: display, host: projector) }
    }
}
