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
                        SectionHeader(title: "Voice & screen", subtitle: "Permissions this app can request directly")
                        HStack(spacing: 8) {
                            Pill(
                                text: environment.speech.microphoneAuthorized ? "mic on" : "mic off",
                                color: environment.speech.microphoneAuthorized ? Palette.success : Palette.warning
                            )
                            Pill(
                                text: environment.speech.speechAuthorized ? "speech on" : "speech off",
                                color: environment.speech.speechAuthorized ? Palette.success : Palette.warning
                            )
                        }
                        Text("Speech recognition needs both the microphone and speech permission. On-device recognition is used when the device supports it.")
                            .font(.caption)
                            .foregroundStyle(Palette.textSecondary)
                        HStack(spacing: 10) {
                            Button("Request voice access") {
                                Task {
                                    await environment.speech.refreshAuthorizationStatus()
                                    environment.refreshCapabilities()
                                }
                            }
                            .buttonStyle(PrimaryButtonStyle())
                            Button("iOS Settings") {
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
                        SectionHeader(title: "Screen capture", subtitle: environment.screen.statusDescription)
                        Text("iOS has no silent screen-recording API. Start a broadcast once and the extension keeps sending frames to the app while it runs.")
                            .font(.caption)
                            .foregroundStyle(Palette.textSecondary)
                        HStack(spacing: 12) {
                            BroadcastPickerView(preferredExtensionIdentifier: "com.skydive.app.broadcast")
                                .frame(width: 60, height: 60)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(environment.screen.isFresh ? "Broadcast active" : "Start a broadcast")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(Palette.textPrimary)
                                Text("Tap the broadcast icon, choose Skydive, then return to the app.")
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
                        SectionHeader(title: "What iOS does not allow", subtitle: "Documented limits, not bugs")
                        Text("""
                        • A third-party app cannot inject taps or keystrokes into another app. Voice Control, Switch Control and AssistiveTouch are user-driven accessibility features with no automation API.
                        • Reading another app's view hierarchy requires private APIs or a Mac-hosted WebDriverAgent session.
                        • Background execution is scheduled by iOS and never guaranteed at a fixed time.
                        • Safari tabs cannot be scripted from another app; the agent uses its own WKWebView instead.
                        """)
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                    }
                }
            }
            .padding(16)
        }
        .screenBackground()
        .navigationTitle("Permissions")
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
