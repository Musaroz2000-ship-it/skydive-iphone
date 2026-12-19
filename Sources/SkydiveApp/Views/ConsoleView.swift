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

                Section(L10n.t("Интеллект", "Intelligence")) {
                    NavigationLink { ModelsView() } label: {
                        Label(L10n.t("AI-модели", "AI Models"), systemImage: "cpu")
                    }
                    NavigationLink { SettingsView() } label: {
                        Label(L10n.t("Настройки агента", "Agent Settings"), systemImage: "dial.medium")
                    }
                }

                Section(L10n.t("Система", "System")) {
                    NavigationLink { PermissionsView() } label: {
                        Label(L10n.t("Доступы и возможности", "Permissions & Capabilities"), systemImage: "lock.shield")
                    }
                    NavigationLink { AutomationView() } label: {
                        Label(L10n.t("Автоматизация", "Automation"), systemImage: "clock.arrow.2.circlepath")
                    }
                }

                Section(L10n.t("Данные", "Data")) {
                    NavigationLink { MemoryView() } label: {
                        Label(L10n.t("Память", "Memory"), systemImage: "brain")
                    }
                    NavigationLink { HistoryView() } label: {
                        Label(L10n.t("История задач", "Task History"), systemImage: "list.bullet.rectangle")
                    }
                    NavigationLink { DiagnosticsView() } label: {
                        Label(L10n.t("Диагностика", "Diagnostics"), systemImage: "stethoscope")
                    }
                }

                Section {
                    Text(L10n.t("Skydive сам не нажимает элементы внутри других приложений iOS. Веб-автоматизация идёт во встроенном браузере, а нажатия в других приложениях требуют дополнительного Mac-узла.", "Skydive never taps inside other apps on iOS by itself. Web automation runs in the in-app browser; cross-app taps require the optional Mac node."))
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle(L10n.t("Настройки", "Console"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var statusCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    StatusDot(color: environment.hasAPIKey ? Palette.success : Palette.warning, pulsing: false)
                    Text(environment.hasAPIKey ? L10n.t("Ключ модели сохранён", "Model key stored") : L10n.t("Ключа API пока нет", "No API key yet"))
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.textPrimary)
                    Spacer()
                    Pill(text: environment.settings.provider.displayName, color: Palette.accentSecondary)
                }
                Text(environment.settings.model)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Palette.textSecondary)
                HStack(spacing: 6) {
                    Pill(text: environment.screen.isFresh ? L10n.t("экран в эфире", "screen live") : L10n.t("экран не транслируется", "screen idle"), color: environment.screen.isFresh ? Palette.success : Palette.textSecondary)
                    Pill(text: environment.externalNodeReachable ? L10n.t("mac-узел", "mac node") : L10n.t("нет mac-узла", "no mac node"), color: environment.externalNodeReachable ? Palette.success : Palette.textSecondary)
                    Pill(text: L10n.t("\(coordinator.steps.filter { $0.status == .succeeded }.count) шагов", "\(coordinator.steps.filter { $0.status == .succeeded }.count) steps"), color: Palette.textSecondary)
                }
            }
        }
    }
}
