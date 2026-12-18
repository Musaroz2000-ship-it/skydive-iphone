import SwiftUI
import SkydiveCore

struct RootView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var coordinator: AgentCoordinator
    @State private var tab: Tab = .agent

    enum Tab: Hashable {
        case agent
        case browser
        case console
    }

    var body: some View {
        TabView(selection: $tab) {
            ChatView()
                .tabItem { Label("Agent", systemImage: "sparkles") }
                .tag(Tab.agent)

            BrowserView()
                .tabItem { Label("Browser", systemImage: "globe") }
                .tag(Tab.browser)

            ConsoleView()
                .tabItem { Label("Console", systemImage: "slider.horizontal.3") }
                .tag(Tab.console)
        }
        .tint(Palette.accent)
        .preferredColorScheme(.dark)
        .task {
            environment.bootstrap()
        }
    }
}
