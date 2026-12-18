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
    @Published var statusDetail = "Ready"
    @Published var lastOutcome: TaskOutcome?
    @Published var lastTaskGoal: String?

    private unowned let environment: AppEnvironment
    private var engine: TaskEngine?
    private var runHandle: Task<Void, Never>?
    private var confirmationContinuation: CheckedContinuation<Bool, Never>?

    init(environment: AppEnvironment) {
        self.environment = environment
        messages.append(
            ChatMessage(
                role: .assistant,
                text: "I'm Skydive. Tell me what to do — I plan it, look at the screen, act with the tools this iPhone really has, and verify each step. Try: “Open DuckDuckGo, compare iPhone 15 Pro Max and Pixel 9 battery life, save the summary to a file.”"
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
        statusDetail = "Planning"
        steps = []
        lastOutcome = nil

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
        statusDetail = "Thinking"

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
        statusDetail = "Stopped"
        isRunning = false
    }

    func resolveConfirmation(_ approved: Bool) {
        pendingConfirmation = nil
        confirmationContinuation?.resume(returning: approved)
        confirmationContinuation = nil
    }

    func clearConversation() {
        messages = [
            ChatMessage(role: .assistant, text: "Conversation cleared. What should I do next?")
        ]
        steps = []
        lastOutcome = nil
        phase = .idle
        statusDetail = "Ready"
    }

    // MARK: - Agent loop

    private func execute(goal: String, assistantID: String) async {
        let startedAt = Date()
        do {
            let client = try environment.makeClient()
            let snapshot = environment.capabilitySnapshot()
            let registry = CapabilityRegistry()
            let systemPrompt = PromptBuilder.system(settings: environment.settings, capabilities: registry.promptSummary(snapshot))
            let planner = LLMAgentPlanner(client: client, settings: environment.settings, systemPrompt: systemPrompt) { [weak self] chunk in
                Task { @MainActor in
                    self?.appendStreaming(chunk, to: assistantID)
                }
            }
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
            finishRun(outcome: outcome, assistantID: assistantID)
        } catch {
            replaceMessage(id: assistantID, text: error.localizedDescription, isError: true)
            isRunning = false
            phase = .failed
            statusDetail = "Failed"
        }
    }

    // MARK: - Chat mode

    private func streamAnswer(question: String, assistantID: String) async {
        do {
            let client = try environment.makeClient()
            let observation = await environment.currentObservation(includeImage: environment.settings.sendScreenImages)
            self.observation = observation
            let memoryContext = await environment.memory.contextBlock(query: question)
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
                        imageBase64JPEG: environment.settings.sendScreenImages ? observation.imageBase64JPEG : nil
                    )
                ],
                temperature: environment.settings.temperature,
                maxTokens: environment.settings.maxTokens
            )
            var full = ""
            for try await event in client.streamChat(request) {
                switch event {
                case .delta(let chunk):
                    full += chunk
                    appendStreaming(chunk, to: assistantID)
                case .completed(let text):
                    if full.isEmpty { full = text }
                case .usage:
                    break
                }
            }
            replaceMessage(id: assistantID, text: full)
            isRunning = false
            phase = .idle
            statusDetail = "Ready"
            if environment.settings.speakAnswers {
                environment.speech.speak(full, rate: environment.settings.speechRate)
            }
        } catch {
            replaceMessage(id: assistantID, text: error.localizedDescription, isError: true)
            isRunning = false
            phase = .failed
            statusDetail = "Failed"
        }
    }

    // MARK: - Event handling

    private func handle(_ event: AgentEvent) {
        switch event {
        case .started:
            phase = .planning
            statusDetail = "Planning"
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
                statusDetail = result.errorMessage ?? "Action failed"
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

    private func finishRun(outcome: TaskOutcome, assistantID: String) {
        if messageText(id: assistantID)?.isEmpty ?? true {
            replaceMessage(id: assistantID, text: outcome.summary)
        } else if outcome.status != .completed {
            appendStreaming("\n\n\(outcome.summary)", to: assistantID)
        }
        isRunning = false
        phase = outcome.status == .completed ? .finished : (outcome.status == .cancelled ? .cancelled : .failed)
        statusDetail = outcome.status == .completed ? "Finished" : "Stopped"
        if environment.settings.speakAnswers {
            environment.speech.speak(outcome.summary, rate: environment.settings.speechRate)
        }
    }

    private func requestConfirmation(_ request: ConfirmationRequest) async -> Bool {
        pendingConfirmation = request
        return await withCheckedContinuation { continuation in
            confirmationContinuation = continuation
        }
    }

    // MARK: - Message helpers

    private func appendStreaming(_ chunk: String, to id: String) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].text += chunk
    }

    private func replaceMessage(id: String, text: String, isError: Bool = false) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].text = text
        messages[index].isError = isError
    }

    private func messageText(id: String) -> String? {
        messages.first(where: { $0.id == id })?.text
    }
}
