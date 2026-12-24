import SwiftUI

struct ProjectorCommands: Commands {
    let host: ProjectorHost
    let session: EventSession

    var body: some Commands {
        CommandMenu("Projector") {
            Button(host.isOpen ? "Close Public Screen" : "Open Public Screen") {
                if host.isOpen { host.close() } else { host.open() }
            }
            .keyboardShortcut("p", modifiers: [.option, .command])
            Button(host.showsTestPattern ? "Hide Test Pattern" : "Show Test Pattern") {
                host.showsTestPattern.toggle()
            }
            .disabled(!host.isOpen)
            Divider()
            ForEach(host.screens, id: \.uuid) { screen in
                Button {
                    host.choose(screen.uuid)
                } label: {
                    if screen.uuid == host.chosenUUID {
                        Label(screen.name, systemImage: "checkmark")
                    } else {
                        Text(screen.name)
                    }
                }
            }
            Divider()
            Button("Reveal Next") { _ = session.display?.handle(.space) }
                .disabled(session.display?.takesKeys != true)
            Button("Hide or Go Back") { _ = session.display?.handle(.leftArrow) }
                .disabled(session.display?.takesKeys != true)
        }
    }
}
