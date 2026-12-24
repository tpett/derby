import SwiftUI

struct ProjectorCommands: Commands {
    let host: ProjectorHost
    let session: EventSession

    var body: some Commands {
        CommandMenu("Projector") {
            Button(host.isOpen ? "Close Public Screen" : "Open Public Screen") {
                if host.isOpen { host.close() } else { host.open() }
            }
            .keyboardShortcut(ProjectorShortcuts.openCloseKey, modifiers: ProjectorShortcuts.openCloseModifiers)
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
            if let engine = session.engine {
                let panel = ProjectorPanelModel(engine: engine, display: session.display, host: host)
                ForEach(panel.buttons) { button in
                    Button(button.title) { panel.show(button) }
                        .keyboardShortcut(button.kind.shortcutKey, modifiers: ProjectorSceneKind.shortcutModifiers)
                        .disabled(button.blocker != nil)
                        .help(button.blocker ?? "Show \(button.title)")
                }
                ForEach(panel.buttons.filter { !$0.choices.isEmpty }) { button in
                    Menu("\(button.title) For") {
                        ForEach(button.choices) { choice in
                            Button {
                                panel.show(choice)
                            } label: {
                                if choice.isCurrent {
                                    Label(choice.title, systemImage: "checkmark")
                                } else {
                                    Text(choice.title)
                                }
                            }
                        }
                    }
                }
                Divider()
            }
            Button("Reveal Next") { _ = session.display?.handle(.space) }
                .disabled(session.display?.takesKeys != true)
            Button("Hide or Go Back") { _ = session.display?.handle(.leftArrow) }
                .disabled(session.display?.takesKeys != true)
        }
    }
}
