import SwiftUI
import UIKit
import SkydiveCore

struct DiagnosticsView: View {
    @EnvironmentObject private var environment: AppEnvironment

    @State private var entries: [DiagnosticsLog.Entry] = []
    @State private var copied = false

    var body: some View {
        List {
            Section("Runtime") {
                infoRow("Model", environment.settings.model)
                infoRow("Provider", environment.settings.provider.displayName)
                infoRow("Base URL", environment.settings.baseURL)
                infoRow("API key", environment.hasAPIKey ? "stored in Keychain" : "missing")
                infoRow("App Group", BroadcastFrameStore.appGroup() != nil ? "available" : "missing (screen capture disabled)")
                infoRow("Screen", environment.screen.statusDescription)
                infoRow("Mac node", environment.externalNodeStatus)
                infoRow("Background runs", environment.settings.backgroundAutomationEnabled ? "enabled" : "disabled")
                infoRow("Version", appVersion)
            }

            Section("Capabilities") {
                ForEach(environment.capabilities) { capability in
                    HStack {
                        Text(capability.displayName)
                            .font(.system(size: 13))
                        Spacer()
                        Text(capability.availability.label)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(capability.availability.isUsable ? Palette.success : Palette.textSecondary)
                    }
                }
            }

            Section {
                if entries.isEmpty {
                    Text("No log entries yet.")
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
                ForEach(entries) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Pill(text: entry.level.rawValue, color: color(for: entry.level))
                            Spacer()
                            Text(entry.timestamp.formatted(date: .omitted, time: .standard))
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Palette.textTertiary)
                        }
                        Text(entry.message)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Palette.textSecondary)
                            .textSelection(.enabled)
                    }
                }
            } header: {
                HStack {
                    Text("Log")
                    Spacer()
                    Button(copied ? "Copied" : "Copy") {
                        UIPasteboard.general.string = renderLog()
                        copied = true
                    }
                    .font(.caption)
                    Button("Clear") {
                        Task {
                            await environment.diagnostics.clear()
                            entries = []
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(Palette.danger)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle("Diagnostics")
        .navigationBarTitleDisplayMode(.inline)
        .task { await reload() }
        .refreshable { await reload() }
    }

    private func reload() async {
        entries = await environment.diagnostics.recent(limit: 200)
        environment.refreshCapabilities()
    }

    private func renderLog() -> String {
        entries.map { "[\($0.timestamp.formatted(.iso8601))] \($0.level.rawValue.uppercased()): \($0.message)" }
            .joined(separator: "\n")
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.textSecondary)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Palette.textPrimary)
                .textSelection(.enabled)
        }
    }

    private func color(for level: LogLevel) -> Color {
        switch level {
        case .debug: return Palette.textSecondary
        case .info: return Palette.accent
        case .warning: return Palette.warning
        case .error: return Palette.danger
        }
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}
