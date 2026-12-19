import SwiftUI
import UIKit
import SkydiveCore

struct PermissionsView: View {
    @EnvironmentObject private var environment: AppEnvironment

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                GlassCard {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader(title: L10n.t("Голос и экран", "Voice & screen"), subtitle: L10n.t("Доступы, которые приложение запрашивает напрямую", "Permissions this app can request directly"))
                        HStack(spacing: 8) {
                            Pill(
                                text: environment.speech.microphoneAuthorized ? L10n.t("микрофон есть", "mic on") : L10n.t("микрофон выкл", "mic off"),
                                color: environment.speech.microphoneAuthorized ? Palette.success : Palette.warning
                            )
                            Pill(
                                text: environment.speech.speechAuthorized ? L10n.t("речь есть", "speech on") : L10n.t("речь выкл", "speech off"),
                                color: environment.speech.speechAuthorized ? Palette.success : Palette.warning
                            )
                        }
                        Text(L10n.t("Распознаванию речи нужны и микрофон, и разрешение на речь. Если устройство поддерживает, распознавание идёт на самом iPhone.", "Speech recognition needs both the microphone and speech permission. On-device recognition is used when the device supports it."))
                            .font(.caption)
                            .foregroundStyle(Palette.textSecondary)
                        HStack(spacing: 10) {
                            Button(L10n.t("Запросить доступ к голосу", "Request voice access")) {
                                Task {
                                    await environment.speech.refreshAuthorizationStatus()
                                    environment.refreshCapabilities()
                                }
                            }
                            .buttonStyle(PrimaryButtonStyle())
                            Button(L10n.t("Настройки iOS", "iOS Settings")) {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }
                            .buttonStyle(SecondaryButtonStyle())
                        }
                    }
                }

                GlassCard {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader(title: L10n.t("Запись экрана", "Screen capture"), subtitle: environment.screen.statusDescription)
                        Text(L10n.t("В iOS нет API тихой записи экрана. Запустите трансляцию один раз — расширение будет отправлять кадры в приложение, пока она идёт.", "iOS has no silent screen-recording API. Start a broadcast once and the extension keeps sending frames to the app while it runs."))
                            .font(.caption)
                            .foregroundStyle(Palette.textSecondary)
                        HStack(spacing: 12) {
                            BroadcastPickerView(preferredExtensionIdentifier: "com.skydive.app.broadcast")
                                .frame(width: 60, height: 60)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(environment.screen.isFresh ? L10n.t("Трансляция активна", "Broadcast active") : L10n.t("Запустите трансляцию", "Start a broadcast"))
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(Palette.textPrimary)
                                Text(L10n.t("Нажмите значок трансляции, выберите Skydive и вернитесь в приложение.", "Tap the broadcast icon, choose Skydive, then return to the app."))
                                    .font(.caption2)
                                    .foregroundStyle(Palette.textSecondary)
                            }
                        }
                    }
                }

                ForEach(environment.capabilities) { capability in
                    CapabilityCard(capability: capability)
                }

                GlassCard {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: L10n.t("Что iOS не разрешает", "What iOS does not allow"), subtitle: L10n.t("Задокументированные ограничения, а не ошибки", "Documented limits, not bugs"))
                        Text(L10n.t("""
                        • Стороннее приложение не может внедрять нажатия и ввод в другое приложение. Voice Control, Switch Control и AssistiveTouch — пользовательские функции доступности без API автоматизации.
                        • Чтение иерархии представлений другого приложения требует приватных API или сессии WebDriverAgent на Mac.
                        • Фоновое выполнение планирует сама iOS, фиксированное время не гарантируется.
                        • Вкладками Safari нельзя управлять из другого приложения; агент использует собственный WKWebView.
                        """, """
                        • A third-party app cannot inject taps or keystrokes into another app. Voice Control, Switch Control and AssistiveTouch are user-driven accessibility features with no automation API.
                        • Reading another app's view hierarchy requires private APIs or a Mac-hosted WebDriverAgent session.
                        • Background execution is scheduled by iOS and never guaranteed at a fixed time.
                        • Safari tabs cannot be scripted from another app; the agent uses its own WKWebView instead.
                        """))
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                    }
                }
            }
            .padding(16)
        }
        .screenBackground()
        .navigationTitle(L10n.t("Доступы", "Permissions"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await environment.speech.refreshAuthorizationStatus()
            environment.refreshCapabilities()
        }
    }
}

struct CapabilityCard: View {
    var capability: CapabilityDescriptor

    private var color: Color {
        switch capability.availability {
        case .available: return Palette.success
        case .needsPermission: return Palette.warning
        case .unavailable: return Palette.textSecondary
        }
    }

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(capability.displayName)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.textPrimary)
                    Spacer()
                    Pill(text: capability.availability.label, color: color)
                }
                Text(capability.availability.detail)
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(capability.limitation)
                    .font(.caption2)
                    .foregroundStyle(Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                if !capability.actions.isEmpty {
                    Text(capability.actions.map(\.rawValue).joined(separator: " · "))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Palette.textTertiary)
                }
            }
        }
    }
}
