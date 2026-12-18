import SwiftUI
import SkydiveCore

struct ConsoleView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var coordinator: AgentCoordinator

    var body: some View {
        NavigationStack {
            List {
                Section {
                    statusCard
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        .cardListRow()
                }

                Section("Intelligence") {
                    NavigationLink { ModelsView() } label: {
                        Label("AI Models", systemImage: "cpu")
                    }
                    NavigationLink { SettingsView() } label: {
                        Label("Agent Settings", systemImage: "dial.medium")
                    }
                }

                Section("System") {
                    NavigationLink { PermissionsView() } label: {
                        Label("Permissions & Capabilities", systemImage: "lock.shield")
                    }
                    NavigationLink { AutomationView() } label: {
                        Label("Automation", systemImage: "clock.arrow.2.circlepath")
                    }
                }

                Section("Data") {
                    NavigationLink { MemoryView() } label: {
                        Label("Memory", systemImage: "brain")
                    }
                    NavigationLink { HistoryView() } label: {
                        Label("Task History", systemImage: "list.bullet.rectangle")
                    }
                    NavigationLink { DiagnosticsView() } label: {
                        Label("Diagnostics", systemImage: "stethoscope")
                    }
                }

                Section {
                    Text("Skydive never taps inside other apps on iOS by itself. Web automation runs in the in-app browser; cross-app taps require the optional Mac node.")
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("Console")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var statusCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    StatusDot(color: environment.hasAPIKey ? Palette.success : Palette.warning, pulsing: false)
                    Text(environment.hasAPIKey ? "Model key stored" : "No API key yet")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.textPrimary)
                    Spacer()
                    Pill(text: environment.settings.provider.displayName, color: Palette.accentSecondary)
                }
                Text(environment.settings.model)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Palette.textSecondary)
                HStack(spacing: 6) {
                    Pill(text: environment.screen.isFresh ? "screen live" : "screen idle", color: environment.screen.isFresh ? Palette.success : Palette.textSecondary)
                    Pill(text: environment.externalNodeReachable ? "mac node" : "no mac node", color: environment.externalNodeReachable ? Palette.success : Palette.textSecondary)
                    Pill(text: "\(coordinator.steps.filter { $0.status == .succeeded }.count) steps", color: Palette.textSecondary)
                }
            }
        }
    }
}
