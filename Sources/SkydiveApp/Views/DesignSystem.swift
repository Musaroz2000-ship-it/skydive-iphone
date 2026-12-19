import SwiftUI
import SkydiveCore

enum Palette {
    static let background = Color(red: 0.027, green: 0.031, blue: 0.047)
    static let surface = Color(red: 0.074, green: 0.082, blue: 0.109)
    static let surfaceElevated = Color(red: 0.105, green: 0.115, blue: 0.15)
    static let stroke = Color.white.opacity(0.08)
    static let accent = Color(red: 0.36, green: 0.85, blue: 1.0)
    static let accentSecondary = Color(red: 0.58, green: 0.47, blue: 1.0)
    static let success = Color(red: 0.38, green: 0.86, blue: 0.62)
    static let warning = Color(red: 1.0, green: 0.76, blue: 0.35)
    static let danger = Color(red: 1.0, green: 0.42, blue: 0.47)
    static let textPrimary = Color.white.opacity(0.94)
    static let textSecondary = Color.white.opacity(0.58)
    static let textTertiary = Color.white.opacity(0.36)

    static let accentGradient = LinearGradient(
        colors: [accent, accentSecondary],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

struct GlassCard<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Palette.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(Palette.stroke, lineWidth: 1)
                    )
            )
    }
}

struct Pill: View {
    var text: String
    var color: Color = Palette.accent
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon).font(.system(size: 9, weight: .bold))
            }
            Text(text)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .textCase(.uppercase)
                .tracking(0.6)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            Capsule().fill(color.opacity(0.14))
        )
    }
}

struct SectionHeader: View {
    var title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.textPrimary)
            if let subtitle {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct StatusDot: View {
    var color: Color
    var pulsing: Bool = false
    @State private var animate = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .overlay(
                Circle()
                    .stroke(color.opacity(0.4), lineWidth: pulsing ? 6 : 0)
                    .scaleEffect(animate ? 1.4 : 0.8)
                    .opacity(animate ? 0 : 0.8)
            )
            .onAppear {
                guard pulsing else { return }
                withAnimation(.easeOut(duration: 1.2).repeatForever(autoreverses: false)) {
                    animate = true
                }
            }
    }
}

struct PhaseColor {
    static func color(for phase: TaskPhase) -> Color {
        switch phase {
        case .planning, .analyzing, .replanning: return Palette.accent
        case .observing, .acting, .verifying: return Palette.accentSecondary
        case .waitingForUser: return Palette.warning
        case .finished: return Palette.success
        case .failed: return Palette.danger
        case .cancelled: return Palette.textSecondary
        case .idle: return Palette.textSecondary
        }
    }
}

struct VoiceOrb: View {
    var isListening: Bool
    var isBusy: Bool
    var action: () -> Void
    @State private var breathe = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(Palette.accentGradient)
                    .frame(width: 64, height: 64)
                    .blur(radius: isListening ? 18 : 10)
                    .opacity(isListening ? 0.85 : 0.45)
                    .scaleEffect(breathe ? 1.12 : 0.92)

                Circle()
                    .fill(Palette.surfaceElevated)
                    .frame(width: 58, height: 58)
                    .overlay(
                        Circle().stroke(Palette.accentGradient, lineWidth: 2)
                    )

                Image(systemName: isListening ? "waveform" : (isBusy ? "hourglass" : "mic.fill"))
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(isListening ? Palette.accent : Palette.textPrimary)
                    .symbolEffect(.variableColor.iterative, isActive: isListening)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isListening ? L10n.t("Остановить запись", "Stop listening") : L10n.t("Начать голосовую команду", "Start voice command"))
        .onAppear {
            withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) {
                breathe = true
            }
        }
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(Color.black.opacity(0.85))
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(
                Capsule().fill(Palette.accentGradient)
            )
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .foregroundStyle(Palette.textPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                Capsule().fill(Palette.surfaceElevated)
            )
            .overlay(Capsule().stroke(Palette.stroke, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct RowLabel: View {
    var title: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(Palette.textPrimary)
            if let detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension View {
    func screenBackground() -> some View {
        background(
            LinearGradient(
                colors: [Palette.background, Color(red: 0.05, green: 0.04, blue: 0.08)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        )
    }

    func cardListRow() -> some View {
        listRowBackground(Palette.surface)
    }
}
