import SwiftUI

@main struct MastoFreeApp: App {
    @State private var appState = AppState()
    @State private var themeStore = ThemeStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appState)
                .environment(themeStore)
                .applyTheme(themeStore)
        }
    }
}
