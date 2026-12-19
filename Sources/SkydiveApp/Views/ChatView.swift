import SwiftUI
import UIKit
import SkydiveCore

struct ChatView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var coordinator: AgentCoordinator

    @State private var input = ""
    @State private var mode: Mode = .agent
    @State private var userAnswer = ""
    @FocusState private var inputFocused: Bool

    enum Mode: String, CaseIterable {
        case agent
        case ask

        var title: String {
            switch self {
            case .agent: return L10n.t("Агент", "Agent")
            case .ask: return L10n.t("Вопрос", "Ask")
            }
        }
    }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()

            VStack(spacing: 0) {
                statusHeader
                Divider().overlay(Palette.stroke)
                transcript
                composer
            }

            VStack {
                Spacer()
                if let request = coordinator.pendingConfirmation {
                    ConfirmationCard(
                        request: request,
                        onApprove: { coordinator.resolveConfirmation(true) },
                        onDecline: { coordinator.resolveConfirmation(false) }
                    )
                    .padding(16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                } else if let question = environment.pendingUserQuestion {
                    UserQuestionCard(
                        question: question,
                        answer: $userAnswer,
                        onSubmit: {
                            environment.answerUserQuestion(userAnswer)
                            userAnswer = ""
                        },
                        onSkip: {
                            environment.answerUserQuestion(nil)
                            userAnswer = ""
                        }
                    )
                    .padding(16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: coordinator.pendingConfirmation?.id)
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: environment.pendingUserQuestion)
        }
        .onChange(of: environment.speech.transcript) { _, newValue in
            if environment.speech.isListening {
                input = newValue
            }
        }
    }

    // MARK: - Header

    private var statusHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            StatusDot(color: PhaseColor.color(for: coordinator.phase), pulsing: coordinator.isRunning)
            VStack(alignment: .leading, spacing: 2) {
                Text(coordinator.phase.displayName)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.textPrimary)
                Text(coordinator.statusDetail)
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 8)
            Pill(text: environment.settings.model.components(separatedBy: "/").last ?? environment.settings.model, color: Palette.accentSecondary)
            if coordinator.isRunning {
                Button {
                    coordinator.stop()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "stop.fill").font(.system(size: 10, weight: .bold))
                        Text(L10n.t("СТОП", "STOP")).font(.system(size: 11, weight: .heavy, design: .rounded))
                    }
                    .foregroundStyle(Palette.danger)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Palette.danger.opacity(0.16)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Palette.background.opacity(0.9))
    }

    // MARK: - Transcript

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if coordinator.steps.isEmpty && coordinator.messages.count <= 1 {
                        IntroCard { suggestion in
                            input = suggestion
                            mode = .agent
                            submit()
                        }
                    }

                    if let observation = coordinator.observation, coordinator.isRunning || !coordinator.steps.isEmpty {
                        ObservationCard(observation: observation)
                    }

                    if !coordinator.steps.isEmpty {
                        StepTimeline(steps: coordinator.steps, phase: coordinator.phase)
                    }

                    ForEach(coordinator.messages) { message in
                        MessageBubble(message: message)
                            .id(message.id)
                    }

                    if coordinator.isRunning && coordinator.messages.last?.text.isEmpty == true {
                        TypingIndicator()
                    }

                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: coordinator.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: coordinator.steps.count) { _, _ in
                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: coordinator.messages.last?.text) { _, _ in
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        }
    }

    // MARK: - Composer

    private var composer: some View {
        VStack(spacing: 10) {
            Picker(L10n.t("Режим", "Mode"), selection: $mode) {
                ForEach(Mode.allCases, id: \.self) { value in
                    Text(value.title).tag(value)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)

            if environment.speech.isListening {
                HStack(spacing: 8) {
                    Image(systemName: "waveform").foregroundStyle(Palette.accent)
                    Text(environment.speech.transcript.isEmpty ? L10n.t("Слушаю…", "Listening…") : environment.speech.transcript)
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                        .lineLimit(2)
                    Spacer()
                }
                .padding(.horizontal, 20)
            }

            HStack(alignment: .bottom, spacing: 10) {
                VoiceOrb(isListening: environment.speech.isListening, isBusy: coordinator.isRunning) {
                    toggleVoice()
                }

                HStack(alignment: .bottom, spacing: 6) {
                    TextField(mode == .agent ? L10n.t("Скажите Skydive, что сделать…", "Tell Skydive what to do…") : L10n.t("Спросите о том, что на экране…", "Ask about what's on screen…"), text: $input, axis: .vertical)
                        .lineLimit(1...4)
                        .focused($inputFocused)
                        .submitLabel(.send)
                        .onSubmit(submit)
                        .font(.system(size: 15))
                        .foregroundStyle(Palette.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)

                    Button(action: submit) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(canSend ? Color.black : Palette.textTertiary)
                            .frame(width: 34, height: 34)
                            .background(
                                Circle().fill(canSend ? Palette.accent : Palette.surfaceElevated)
                            )
                    }
                    .disabled(!canSend)
                    .padding(.trailing, 6)
                    .padding(.bottom, 6)
                }
                .background(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Palette.surface)
                        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Palette.stroke, lineWidth: 1))
                )
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(Palette.background)
    }

    private var canSend: Bool {
        !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !coordinator.isRunning
    }

    private func submit() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !coordinator.isRunning else { return }
        input = ""
        inputFocused = false
        if mode == .agent {
            coordinator.runTask(goal: text)
        } else {
            coordinator.ask(text)
        }
    }

    private func toggleVoice() {
        if environment.speech.isListening {
            environment.speech.stop()
            return
        }
        environment.speech.start { partial in
            input = partial
        } onFinal: { finalText in
            input = finalText
            submit()
        }
    }
}

// MARK: - Components

struct IntroCard: View {
    var onSuggestion: (String) -> Void

    private var suggestions: [String] {
        [
            L10n.t("Сравни время работы iPhone 15 Pro Max и Pixel 9 и сохрани итог", "Compare iPhone 15 Pro Max and Pixel 9 battery life and save a summary"),
            L10n.t("Найди три бесплатных урока по SwiftUI и сохрани ссылки в файл", "Find three free SwiftUI tutorials and save the links to a file"),
            L10n.t("Посмотри на мой экран и скажи, о чём эта страница", "Check my screen and tell me what this page is about")
        ]
    }

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles").foregroundStyle(Palette.accent)
                    Text(L10n.t("Автономный режим", "Autonomous mode"))
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.textPrimary)
                }
                Text(L10n.t("Skydive планирует, смотрит на экран, действует и проверяет результат. Веб-задачи выполняются во встроенном браузере, где агент читает DOM и нажимает элементы. Нажатия внутри других приложений требуют дополнительного Mac-узла: публичного API для этого в iOS нет.", "Skydive plans, observes, acts and verifies. Web work runs in the in-app browser, where the agent can read the DOM and click. Tapping inside other apps needs the optional Mac node — iOS has no public API for it."))
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
                ForEach(suggestions, id: \.self) { suggestion in
                    Button {
                        onSuggestion(suggestion)
                    } label: {
                        HStack {
                            Text(suggestion)
                                .font(.system(size: 13))
                                .multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 11, weight: .bold))
                        }
                        .foregroundStyle(Palette.textPrimary)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.surfaceElevated))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct MessageBubble: View {
    var message: ChatMessage

    private var isUser: Bool { message.role == .user }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if isUser { Spacer(minLength: 24) }

            if !isUser {
                ZStack {
                    Circle().fill(Palette.accentGradient).frame(width: 26, height: 26)
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.black.opacity(0.8))
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                if message.text.isEmpty {
                    Text("…").foregroundStyle(Palette.textTertiary)
                } else {
                    Text(formatted(message.text))
                        .font(.system(size: 15))
                        .foregroundStyle(message.isError ? Palette.danger : Palette.textPrimary)
                        .textSelection(.enabled)
                }
                Text(message.createdAt.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 10))
                    .foregroundStyle(Palette.textTertiary)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(isUser ? Palette.accent.opacity(0.16) : Palette.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(isUser ? Palette.accent.opacity(0.25) : Palette.stroke, lineWidth: 1)
                    )
            )

            if !isUser { Spacer(minLength: 24) }
        }
    }

    private func formatted(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}

struct TypingIndicator: View {
    @State private var phase = 0.0

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3) { index in
                Circle()
                    .fill(Palette.accent.opacity(0.8))
                    .frame(width: 6, height: 6)
                    .scaleEffect(phase == Double(index) ? 1.4 : 0.8)
            }
        }
        .padding(.leading, 36)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) {
                phase = 2
            }
        }
    }
}

struct StepTimeline: View {
    var steps: [PlanStep]
    var phase: TaskPhase

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(L10n.t("План", "Plan"))
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .textCase(.uppercase)
                        .tracking(0.8)
                        .foregroundStyle(Palette.textSecondary)
                    Spacer()
                    Pill(text: L10n.t("\(steps.filter { $0.status == .succeeded }.count) из \(steps.count) готово", "\(steps.filter { $0.status == .succeeded }.count)/\(steps.count) done"), color: Palette.success)
                }
                ForEach(steps) { step in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: icon(for: step.status))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(color(for: step.status))
                            .frame(width: 18)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(step.title)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(step.status == .pending ? Palette.textSecondary : Palette.textPrimary)
                            if let summary = step.resultSummary, !summary.isEmpty {
                                Text(summary)
                                    .font(.caption2)
                                    .foregroundStyle(Palette.textTertiary)
                                    .lineLimit(2)
                            }
                        }
                        Spacer(minLength: 4)
                        if step.attempts > 1 {
                            Text("×\(step.attempts)")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Palette.warning)
                        }
                    }
                    if step.id != steps.last?.id {
                        Divider().overlay(Palette.stroke)
                    }
                }
            }
        }
    }

    private func icon(for status: StepStatus) -> String {
        switch status {
        case .pending: return "circle"
        case .running: return "circle.dotted"
        case .succeeded: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        case .skipped: return "minus.circle"
        case .cancelled: return "xmark.circle"
        case .needsConfirmation: return "hand.raised.fill"
        }
    }

    private func color(for status: StepStatus) -> Color {
        switch status {
        case .pending: return Palette.textTertiary
        case .running: return Palette.accent
        case .succeeded: return Palette.success
        case .failed: return Palette.danger
        case .skipped: return Palette.textSecondary
        case .cancelled: return Palette.warning
        case .needsConfirmation: return Palette.warning
        }
    }
}

struct ObservationCard: View {
    var observation: Observation
    @State private var expanded = false

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "eye").foregroundStyle(Palette.accentSecondary)
                    Text(L10n.t("Что видит агент", "What the agent sees"))
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.textSecondary)
                    Spacer()
                    Pill(text: observation.source.rawValue, color: Palette.accentSecondary)
                }

                Text(observation.summary.isEmpty ? L10n.t("Нет читаемого содержимого.", "No readable content.") : observation.summary)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(expanded ? nil : 3)

                if let base64 = observation.imageBase64JPEG,
                   let data = Data(base64Encoded: base64),
                   let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxHeight: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                if expanded {
                    if !observation.context.isEmpty {
                        Text(observation.context)
                            .font(.caption2)
                            .foregroundStyle(Palette.textTertiary)
                    }
                    if !observation.elements.isEmpty {
                        FlowRow(spacing: 6) {
                            ForEach(observation.elements.prefix(24)) { element in
                                Pill(text: element.label, color: element.isSecure ? Palette.warning : Palette.textSecondary)
                            }
                        }
                    }
                    if !observation.text.isEmpty {
                        Text(TextSanitizer.truncate(SecureContentDetector.redact(observation.text), limit: 1200))
                            .font(.caption2.monospaced())
                            .foregroundStyle(Palette.textSecondary)
                            .textSelection(.enabled)
                    }
                }

                Button(expanded ? L10n.t("Свернуть", "Show less") : L10n.t("Подробнее", "Show details")) {
                    withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.accent)
            }
        }
    }
}

/// Minimal wrapping layout for element chips.
struct FlowRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > width && x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

struct ConfirmationCard: View {
    var request: ConfirmationRequest
    var onApprove: () -> Void
    var onDecline: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "hand.raised.fill").foregroundStyle(Palette.warning)
                Text(L10n.t("Подтвердите действие", "Confirm action"))
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.textPrimary)
                Spacer()
                Pill(text: L10n.t("нужно решение", "needs you"), color: Palette.warning)
            }
            Text(request.title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Palette.textPrimary)
            Text(request.detail)
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button(L10n.t("Отклонить", "Decline"), action: onDecline)
                    .buttonStyle(SecondaryButtonStyle())
                Button(L10n.t("Подтвердить", "Approve"), action: onApprove)
                    .buttonStyle(PrimaryButtonStyle())
                Spacer()
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Palette.surfaceElevated)
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(Palette.warning.opacity(0.35), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.4), radius: 20, y: 8)
        )
    }
}

struct UserQuestionCard: View {
    var question: String
    @Binding var answer: String
    var onSubmit: () -> Void
    var onSkip: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "questionmark.bubble.fill").foregroundStyle(Palette.accent)
                Text(L10n.t("Агенту нужен ответ", "The agent needs an answer"))
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.textPrimary)
                Spacer()
            }
            Text(question)
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
            TextField(L10n.t("Ваш ответ", "Your answer"), text: $answer, axis: .vertical)
                .lineLimit(1...3)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14).fill(Palette.surface))
                .foregroundStyle(Palette.textPrimary)
            HStack(spacing: 10) {
                Button(L10n.t("Пропустить", "Skip"), action: onSkip)
                    .buttonStyle(SecondaryButtonStyle())
                Button(L10n.t("Отправить", "Send"), action: onSubmit)
                    .buttonStyle(PrimaryButtonStyle())
                Spacer()
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Palette.surfaceElevated)
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(Palette.accent.opacity(0.3), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.4), radius: 20, y: 8)
        )
    }
}
