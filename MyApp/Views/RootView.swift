import SwiftUI

struct RootView: View {
    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme

    var body: some View {
        Group {
            if app.isLoggedIn {
                MainTabView()
                    .id(app.currentID)
            } else {
                LoginView()
            }
        }
        .themedBackground()
        .task(id: app.currentID) { await app.restoreSession() }
    }
}

enum AppTab: Hashable {
    case home, explore, notifications, me, search
}

struct MainTabView: View {
    @State private var selection: AppTab = .home
    @State private var composeContext: ComposeContext?

    var body: some View {
        TabView(selection: $selection) {
            Tab("Home", systemImage: "house", value: AppTab.home) {
                TabStack { HomeView() }
            }
            Tab("Explore", systemImage: "globe", value: AppTab.explore) {
                TabStack { ExploreView() }
            }
            Tab("Notifications", systemImage: "bell", value: AppTab.notifications) {
                TabStack { NotificationsView() }
            }
            Tab("Profile", systemImage: "person.crop.circle", value: AppTab.me) {
                TabStack { MeView() }
            }
            Tab(value: AppTab.search, role: .search) {
                TabStack { SearchView() }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .environment(\.compose, { composeContext = $0 })
        .sheet(item: $composeContext) { context in
            ComposeView(context: context)
        }
    }
}

/// Toolbar button that opens the compose sheet.
struct ComposeToolbarButton: ToolbarContent {
    @Environment(\.compose) private var compose

    var body: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button {
                compose(ComposeContext())
            } label: {
                Label("New Post", systemImage: "square.and.pencil")
            }
        }
    }
}

struct MeView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        if let me = app.me {
            ProfileView(account: me)
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle("Profile")
        }
    }
}
