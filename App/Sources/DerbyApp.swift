import SwiftUI

@main
struct DerbyApp: App {
    var body: some Scene {
        WindowGroup { Text("Derby") }
    }
}

enum SidebarScreen: CaseIterable {
    case raceControl

    var title: String { "" }
    var shortcutDigit: Character { " " }
}
