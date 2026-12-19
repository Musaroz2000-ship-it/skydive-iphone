import SwiftUI
import UIKit
import SkydiveCore

struct DiagnosticsView: View {
    @EnvironmentObject private var environment: AppEnvironment

    @State private var entries: [DiagnosticsLog.Entry] = []
    @State private var copied = false
    @State private var timings: [LLMTiming] = []

    var body: some View {
        List {
            Section(L10n.t("Работа", "Runtime")) {
                infoRow(L10n.t("Модель", "Model"), environment.settings.model)
                infoRow(L10n.t("Провайдер", "Provider"), environment.settings.provider.displayName)
                infoRow(L10n.t("Базовый URL", "Base URL"), environment.settings.baseURL)
                infoRow(L10n.t("API-ключ", "API key"), environment.hasAPIKey ? L10n.t("в Keychain", "stored in Keychain") : L10n.t("отсутствует", "missing"))
                infoRow(L10n.t("App Group", "App Group"), BroadcastFrameStore.appGroup() != nil ? L10n.t("доступна", "available") : L10n.t("нет (запись экрана отключена)", "missing (screen capture disabled)"))
                infoRow(L10n.t("Экран", "Screen"), environment.screen.statusDescription)
                infoRow(L10n.t("Mac-узел", "Mac node"), environment.externalNodeStatus)
                infoRow(L10n.t("Фоновые задачи", "Background runs"), environment.settings.backgroundAutomationEnabled ? L10n.t("включены", "enabled") : L10n.t("выключены", "disabled"))
                infoRow(L10n.t("Версия", "Version"), appVersion)
            }

            Section {
                if let average = environment.timings.averageFirstTokenMilliseconds() {
                    infoRow(L10n.t("Средний первый токен", "Average first token"), "\(average) " + L10n.t("мс", "ms"))
                }
                if let last = environment.coordinator.lastFirstTokenMilliseconds {
                    infoRow(L10n.t("Последний первый токен", "Last first token"), "\(last) " + L10n.t("мс", "ms"))
                }
                if timings.isEmpty {
                    Text(L10n.t("Замеров пока нет — отправьте сообщение.", "No measurements yet — send a message."))
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
                ForEach(timings) { timing in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(timing.stage)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Palette.accent)
                        Text(timing.diagnosticLine)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Palette.textSecondary)
                    }
                }
            } header: {
                HStack {
                    Text(L10n.t("Скорость модели", "Model speed"))
                    Spacer()
                    Button(action: resetTimings) {
                        Text(L10n.t("Сбросить", "Reset"))
                            .font(.caption)
                    }
                }
            }

            Section(L10n.t("Возможности", "Capabilities")) {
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
                    Text(L10n.t("Записей в журнале пока нет.", "No log entries yet."))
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
                    Text(L10n.t("Журнал", "Log"))
                    Spacer()
                    Button(action: copyLog) {
                        Text(copied ? L10n.t("Скопировано", "Copied") : L10n.t("Копировать", "Copy"))
                            .font(.caption)
                    }
                    Button(action: clearLog) {
                        Text(L10n.t("Очистить", "Clear"))
                            .font(.caption)
                            .foregroundStyle(Palette.danger)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle(L10n.t("Диагностика", "Diagnostics"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await reload() }
        .refreshable { await reload() }
    }

    private func resetTimings() {
        environment.timings.reset()
        timings = []
    }

    private func copyLog() {
        UIPasteboard.general.string = renderLog()
        copied = true
    }

    private func clearLog() {
        Task {
            await environment.diagnostics.clear()
            entries = []
        }
    }

    private func reload() async {
        entries = await environment.diagnostics.recent(limit: 200)
        timings = Array(environment.timings.recent.reversed())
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
