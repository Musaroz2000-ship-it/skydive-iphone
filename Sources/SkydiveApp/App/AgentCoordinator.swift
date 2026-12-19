import Foundation
import SwiftUI
import SkydiveCore

@MainActor
final class AgentCoordinator: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var steps: [PlanStep] = []
    @Published var phase: TaskPhase = .idle
    @Published var isRunning = false
    @Published var observation: Observation?
    @Published var pendingConfirmation: ConfirmationRequest?
    @Published var statusDetail = L10n.t("Готов", "Ready")
    @Published var lastOutcome: TaskOutcome?
    @Published var lastTaskGoal: String?
    @Published var lastFirstTokenMilliseconds: Int?

    private var streamBuffer = ""
    private var streamFlushTask: Task<Void, Never>?

    private unowned let environment: AppEnvironment
    private var engine: TaskEngine?
    private var runHandle: Task<Void, Never>?
    private var confirmationContinuation: CheckedContinuation<Bool, Never>?

    init(environment: AppEnvironment) {
        self.environment = environment
        messages.append(
            ChatMessage(
                role: .assistant,
                text: L10n.t(
                    "Я Skydive. Скажите, что нужно сделать: я составлю план, посмотрю на экран, выполню действия доступными на этом iPhone средствами и проверю каждый шаг. Например: «Открой DuckDuckGo, сравни время работы iPhone 15 Pro Max и Pixel 9 и сохрани итог в файл».",
                    "I'm Skydive. Tell me what to do — I plan it, look at the screen, act with the tools this iPhone really has, and verify each step. Try: “Open DuckDuckGo, compare iPhone 15 Pro Max and Pixel 9 battery life, save the summary to a file.”"
                )
            )
        )
    }

    // MARK: - Commands

    func runTask(goal: String) {
        let trimmed = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isRunning else { return }
        lastTaskGoal = trimmed
        messages.append(ChatMessage(role: .user, text: trimmed))
        let assistantID = UUID().uuidString
        messages.append(ChatMessage(id: assistantID, role: .assistant, text: ""))
        isRunning = true
        phase = .planning
        statusDetail = L10n.t("Планирую…", "Planning…")
        steps = []
        lastOutcome = nil
        resetStreamBuffer()

        runHandle = Task { [weak self] in
            await self?.execute(goal: trimmed, assistantID: assistantID)
        }
    }

    func ask(_ question: String) {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isRunning else { return }
        messages.append(ChatMessage(role: .user, text: trimmed))
        let assistantID = UUID().uuidString
        messages.append(ChatMessage(id: assistantID, role: .assistant, text: ""))
        isRunning = true
        phase = .analyzing
        statusDetail = L10n.t("Думаю…", "Thinking…")
        resetStreamBuffer()

        runHandle = Task { [weak self] in
            await self?.streamAnswer(question: trimmed, assistantID: assistantID)
        }
    }

    func stop() {
        runHandle?.cancel()
        if let engine {
            Task { await engine.stop() }
        }
        environment.speech.stopSpeaking()
        resolveConfirmation(false)
        environment.answerUserQuestion(nil)
        phase = .cancelled
        statusDetail = L10n.t("Остановлено", "Stopped")
        isRunning = false
        resetStreamBuffer()
    }

    func resolveConfirmation(_ approved: Bool) {
        pendingConfirmation = nil
        confirmationContinuation?.resume(returning: approved)
        confirmationContinuation = nil
    }

    func clearConversation() {
        messages = [
            ChatMessage(
                role: .assistant,
                text: L10n.t("Диалог очищен. Что сделать дальше?", "Conversation cleared. What should I do next?")
            )
        ]
        steps = []
        lastOutcome = nil
        phase = .idle
        statusDetail = L10n.t("Готов", "Ready")
        resetStreamBuffer()
    }

    // MARK: - Agent loop

    private func execute(goal: String, assistantID: String) async {
        let startedAt = Date()
        do {
            let client = try environment.makeClient()
            let snapshot = environment.capabilitySnapshot()
            let registry = CapabilityRegistry()
            let systemPrompt = PromptBuilder.system(settings: environment.settings, capabilities: registry.promptSummary(snapshot))
            let planner = LLMAgentPlanner(
                client: client,
                settings: environment.settings,
                systemPrompt: systemPrompt,
                onDelta: { [weak self] chunk in
                    Task { @MainActor in
                        self?.appendStreaming(chunk, to: assistantID)
                    }
                },
                onTiming: { [weak self] timing in
                    Task { @MainActor in
                        self?.record(timing)
                    }
                }
            )
            let policy = SecurityPolicy(
                allowExternalNode: environment.settings.externalNodeEnabled,
                autoApproveLowRisk: environment.settings.autoApproveLowRisk
            )
            let confirmer = ClosureConfirmer { [weak self] request in
                await self?.requestConfirmation(request) ?? false
            }
            let engine = TaskEngine(
                planner: planner,
                executor: environment.executor,
                policy: policy,
                confirmer: confirmer,
                logger: environment.logger,
                config: TaskEngine.Configuration(maxSteps: environment.settings.maxSteps, maxReplans: environment.settings.maxReplans),
                emit: { [weak self] event in
                    Task { @MainActor in
                        self?.handle(event)
                    }
                }
            )
            self.engine = engine
            let memoryContext = await environment.memory.contextBlock(query: goal)
            let outcome = await engine.run(
                task: AgentTask(goal: goal, allowScreenImages: environment.settings.sendScreenImages),
                memory: memoryContext
            )
            await environment.recordOutcome(outcome, goal: goal, startedAt: startedAt)
            let answer = await localizedAnswer(outcome.summary, using: client)
            finishRun(outcome: outcome, answer: answer, assistantID: assistantID)
        } catch {
            replaceMessage(id: assistantID, text: error.localizedDescription, isError: true)
            isRunning = false
            phase = .failed
            statusDetail = L10n.t("Ошибка", "Failed")
        }
    }

    // MARK: - Chat mode

    private func streamAnswer(question: String, assistantID: String) async {
        do {
            let client = try environment.makeClient()
            statusDetail = L10n.t("Смотрю на экран…", "Looking at the screen…")
            // Memory and screen analysis run together, and the screen gets a deadline: a slow OCR
            // pass must not delay the first token.
            async let memoryTask = environment.memory.contextBlock(query: question)
            async let observationTask = environment.observationIfReady(within: 1.5)
            let (memoryContext, observation) = await (memoryTask, observationTask)
            self.observation = observation
            let prompt = PromptBuilder.chat(question: question, observation: observation, memory: memoryContext)
            let registry = CapabilityRegistry()
            let systemPrompt = PromptBuilder.system(settings: environment.settings, capabilities: registry.promptSummary(environment.capabilitySnapshot()))
            let request = ChatRequest(
                model: environment.settings.model,
                messages: [
                    ChatMessage(role: .system, text: systemPrompt),
                    ChatMessage(
                        role: .user,
                        text: prompt,
                        imageBase64JPEG: environment.settings.sendScreenImages ? observation?.imageBase64JPEG : nil
                    )
                ],
                temperature: environment.settings.temperature,
                maxTokens: environment.settings.maxTokens
            )
            statusDetail = L10n.t("Подключаюсь к модели…", "Connecting to the model…")
            let started = Date()
            var firstTokenAt: Date?
            var full = ""
            for try await event in client.streamChat(request) {
                switch event {
                case .delta(let chunk):
                    if firstTokenAt == nil, !chunk.isEmpty {
                        firstTokenAt = Date()
                        statusDetail = L10n.t("Печатаю…", "Writing…")
                    }
                    full += chunk
                    appendStreaming(chunk, to: assistantID)
                case .completed(let text):
                    if full.isEmpty { full = text }
                case .usage:
                    break
                }
            }
            let timing = LLMTiming(
                stage: "chat",
                firstTokenMilliseconds: firstTokenAt.map { Int($0.timeIntervalSince(started) * 1000) },
                totalMilliseconds: Int(Date().timeIntervalSince(started) * 1000),
                promptCharacters: prompt.count + systemPrompt.count,
                outputCharacters: full.count
            )
            record(timing)
            let answer = await localizedAnswer(full, using: client)
            replaceMessage(id: assistantID, text: answer)
            isRunning = false
            phase = .idle
            statusDetail = L10n.t("Готов", "Ready")
            if environment.settings.speakAnswers {
                environment.speech.speak(answer, rate: environment.settings.speechRate)
            }
        } catch {
            replaceMessage(id: assistantID, text: error.localizedDescription, isError: true)
            isRunning = false
            phase = .failed
            statusDetail = L10n.t("Ошибка", "Failed")
        }
    }

    /// One extra short request, only when the model ignored the language directive. Skipped for
    /// code, URLs and short answers by `LanguageGuard`.
    private func localizedAnswer(_ text: String, using client: LLMClient) async -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard environment.settings.autoTranslateAnswers,
              LanguageGuard.needsTranslation(trimmed, for: environment.settings.language) else {
            return text
        }
        statusDetail = L10n.t("Перевожу ответ…", "Translating the answer…")
        let request = ChatRequest(
            model: environment.settings.model,
            messages: [
                ChatMessage(
                    role: .system,
                    text: L10n.t("Ты переводчик. Верни только перевод, без пояснений.", "You are a translator. Return the translation only, without commentary.")
                ),
                ChatMessage(role: .user, text: PromptBuilder.translation(text: trimmed, to: environment.settings.language))
            ],
            temperature: 0.1,
            maxTokens: environment.settings.maxTokens
        )
        var translated = ""
        do {
            for try await event in client.streamChat(request) {
                switch event {
                case .delta(let chunk):
                    translated += chunk
                case .completed(let full):
                    if translated.isEmpty { translated = full }
                case .usage:
                    break
                }
            }
        } catch {
            await environment.diagnostics.append(
                .warning,
                L10n.t("Перевод не удался: ", "Translation failed: ") + error.localizedDescription
            )
            return text
        }
        let cleaned = translated.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? text : cleaned
    }

    private func record(_ timing: LLMTiming) {
        environment.timings.record(timing)
        if let first = timing.firstTokenMilliseconds {
            lastFirstTokenMilliseconds = first
        }
    }

    // MARK: - Event handling

    private func handle(_ event: AgentEvent) {
        switch event {
        case .started:
            phase = .planning
            statusDetail = L10n.t("Планирую…", "Planning…")
        case .phase(let newPhase):
            phase = newPhase
            statusDetail = newPhase.displayName
        case .planUpdated(let newSteps):
            steps = newSteps
        case .stepUpdated(let step):
            if let index = steps.firstIndex(where: { $0.id == step.id }) {
                steps[index] = step
            } else {
                steps.append(step)
            }
        case .observation(let newObservation):
            observation = newObservation
            environment.lastObservation = newObservation
        case .actionStarted(let action):
            statusDetail = action.summary
        case .actionFinished(_, let result):
            if !result.succeeded {
                statusDetail = result.errorMessage ?? L10n.t("Действие не удалось", "Action failed")
            }
        case .assistantChunk:
            break
        case .assistantMessage(let text):
            messages.append(ChatMessage(role: .assistant, text: text))
        case .confirmationRequested(let request):
            pendingConfirmation = request
        case .confirmationResolved:
            pendingConfirmation = nil
        case .log(let level, let message):
            if level == .warning || level == .error {
                statusDetail = message
            }
        case .finished(let outcome):
            lastOutcome = outcome
            steps = outcome.steps
        }
    }

    private func finishRun(outcome: TaskOutcome, answer: String, assistantID: String) {
        let current = messageText(id: assistantID) ?? ""
        if current.isEmpty {
            replaceMessage(id: assistantID, text: answer)
        } else if outcome.status != .completed, current != answer {
            replaceMessage(id: assistantID, text: current + "\n\n" + answer)
        }
        isRunning = false
        phase = outcome.status == .completed ? .finished : (outcome.status == .cancelled ? .cancelled : .failed)
        statusDetail = outcome.status == .completed
            ? L10n.t("Готово", "Finished")
            : L10n.t("Остановлено", "Stopped")
        if environment.settings.speakAnswers {
            environment.speech.speak(answer, rate: environment.settings.speechRate)
        }
    }

    private func requestConfirmation(_ request: ConfirmationRequest) async -> Bool {
        pendingConfirmation = request
        return await withCheckedContinuation { continuation in
            confirmationContinuation = continuation
        }
    }

    // MARK: - Message helpers

    /// Deltas arrive far faster than SwiftUI can lay out text. They are buffered and flushed about
    /// 25 times per second, which keeps the stream smooth without dropping tokens.
    private func appendStreaming(_ chunk: String, to id: String) {
        streamBuffer += chunk
        guard streamFlushTask == nil else { return }
        streamFlushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 40_000_000)
            self?.flushStreamBuffer(to: id)
        }
    }

    private func flushStreamBuffer(to id: String) {
        streamFlushTask = nil
        let text = streamBuffer
        streamBuffer = ""
        guard !text.isEmpty, let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].text += text
    }

    private func resetStreamBuffer() {
        streamFlushTask?.cancel()
        streamFlushTask = nil
        streamBuffer = ""
    }

    private func replaceMessage(id: String, text: String, isError: Bool = false) {
        resetStreamBuffer()
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].text = text
        messages[index].isError = isError
    }

    private func messageText(id: String) -> String? {
        messages.first(where: { $0.id == id })?.text
    }
}
