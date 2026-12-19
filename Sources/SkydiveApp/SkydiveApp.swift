import SwiftUI
import SkydiveCore

@main
struct SkydiveApp: App {
    @StateObject private var environment = AppEnvironment.shared

    init() {
        BackgroundAutomation.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(environment)
                .environmentObject(environment.coordinator)
                .tint(Palette.accent)
                .preferredColorScheme(.dark)
        }
    }
}
