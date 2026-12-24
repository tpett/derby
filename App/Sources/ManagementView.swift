import SwiftUI

struct ManagementView: View {
    @Bindable var navigation: AppNavigation

    var body: some View {
        NavigationSplitView {
            List(SidebarScreen.allCases, selection: $navigation.selection) { screen in
                Label(screen.title, systemImage: screen.systemImage)
                    .tag(screen)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 280)
        } detail: {
            PlaceholderScreen(screen: navigation.selection)
        }
        .frame(minWidth: 1000, minHeight: 640)
    }
}

struct PlaceholderScreen: View {
    let screen: SidebarScreen

    var body: some View {
        Text(screen.title.uppercased())
            .font(.custom(Theme.fontFamily, size: 28).weight(.bold))
            .foregroundStyle(Theme.color(.ink))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.color(.paper))
    }
}

struct PublicWindowPlaceholder: View {
    var body: some View {
        Text("PUBLIC SCREEN")
            .font(.custom(Theme.fontFamily, size: 56).weight(.bold))
            .foregroundStyle(Theme.color(.cream))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.color(.navyDeep))
    }
}
