import Foundation

public struct ActionDecision: Sendable {
    public var action: ActionRequest?
    public var reasoning: String
    public var expectedOutcome: String
    public var isDone: Bool
    public var answer: String?

    public init(action: ActionRequest? = nil, reasoning: String = "", expectedOutcome: String = "", isDone: Bool = false, answer: String? = nil) {
        self.action = action
        self.reasoning = reasoning
        self.expectedOutcome = expectedOutcome
        self.isDone = isDone
        self.answer = answer
    }
}

public struct VerificationVerdict: Sendable {
    public var success: Bool
    public var reason: String

    public init(success: Bool, reason: String) {
        self.success = success
        self.reason = reason
    }
}

public enum PlannerError: LocalizedError, Sendable {
    case invalidPlan(String)
    case invalidDecision(String)
    case invalidVerification(String)

    public var errorDescription: String? {
        switch self {
        case .invalidPlan(let raw): return "The model did not return a usable plan: \(TextSanitizer.truncate(raw, limit: 300))"
        case .invalidDecision(let raw): return "The model did not return a usable action: \(TextSanitizer.truncate(raw, limit: 300))"
        case .invalidVerification(let raw): return "The model did not return a usable verification: \(TextSanitizer.truncate(raw, limit: 300))"
        }
    }
}

public protocol Planning: Sendable {
    func makePlan(goal: String, memory: String, allowedActions: [ActionKind]) async throws -> [PlanStep]
    func decide(step: PlanStep, observation: Observation, history: [StepRecord], allowedActions: [ActionKind]) async throws -> ActionDecision
    func verify(step: PlanStep, action: ActionRequest, result: ActionResult, after: Observation) async throws -> VerificationVerdict
    func replan(goal: String, steps: [PlanStep], failure: String, observation: Observation, allowedActions: [ActionKind]) async throws -> [PlanStep]
    func finalAnswer(goal: String, steps: [PlanStep], deliverables: [String]) async throws -> String
}

public struct LLMAgentPlanner: Planning {
    private let client: LLMClient
    private let settings: AgentSettings
    private let systemPrompt: String
    private let onDelta: @Sendable (String) -> Void

    public init(
        client: LLMClient,
        settings: AgentSettings,
        systemPrompt: String,
        onDelta: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        self.client = client
        self.settings = settings
        self.systemPrompt = systemPrompt
        self.onDelta = onDelta
    }

    public func makePlan(goal: String, memory: String, allowedActions: [ActionKind]) async throws -> [PlanStep] {
        let raw = try await complete(PromptBuilder.plan(goal: goal, memory: memory, allowedActions: allowedActions), jsonMode: true)
        guard let object = JSONObject(ModelOutputParser.extractJSONObject(from: raw)),
              let steps = object.array("steps"), !steps.isEmpty else {
            throw PlannerError.invalidPlan(raw)
        }
        let parsed = parseSteps(steps)
        guard !parsed.isEmpty else { throw PlannerError.invalidPlan(raw) }
        return parsed
    }

    public func decide(step: PlanStep, observation: Observation, history: [StepRecord], allowedActions: [ActionKind]) async throws -> ActionDecision {
        let raw = try await complete(
            PromptBuilder.decision(step: step, observation: observation, history: history, allowedActions: allowedActions),
            jsonMode: true
        )
        guard let object = JSONObject(ModelOutputParser.extractJSONObject(from: raw)) else {
            throw PlannerError.invalidDecision(raw)
        }
        let reasoning = object.string("reasoning") ?? ""
        let expected = object.string("expected_outcome") ?? step.expectedOutcome
        if object.bool("done") == true {
            return ActionDecision(reasoning: reasoning, expectedOutcome: expected, isDone: true, answer: object.string("answer") ?? reasoning)
        }
        guard let actionObject = object.object("action"),
              let kindRaw = actionObject.string("kind"),
              let kind = ActionKind(rawValue: kindRaw) else {
            throw PlannerError.invalidDecision(raw)
        }
        let action = ActionRequest(
            kind: kind,
            parameters: actionObject.stringMap("parameters"),
            rationale: actionObject.string("rationale") ?? reasoning,
            requiresConfirmation: actionObject.bool("requires_confirmation") ?? false
        )
        return ActionDecision(action: action, reasoning: reasoning, expectedOutcome: expected)
    }

    public func verify(step: PlanStep, action: ActionRequest, result: ActionResult, after: Observation) async throws -> VerificationVerdict {
        let raw = try await complete(
            PromptBuilder.verification(step: step, action: action, result: result, after: after),
            jsonMode: true
        )
        guard let object = JSONObject(ModelOutputParser.extractJSONObject(from: raw)),
              let success = object.bool("success") else {
            throw PlannerError.invalidVerification(raw)
        }
        return VerificationVerdict(success: success, reason: object.string("reason") ?? "")
    }

    public func replan(goal: String, steps: [PlanStep], failure: String, observation: Observation, allowedActions: [ActionKind]) async throws -> [PlanStep] {
        let raw = try await complete(
            PromptBuilder.replan(goal: goal, steps: steps, failure: failure, observation: observation, allowedActions: allowedActions),
            jsonMode: true
        )
        guard let object = JSONObject(ModelOutputParser.extractJSONObject(from: raw)),
              let stepsArray = object.array("steps"), !stepsArray.isEmpty else {
            throw PlannerError.invalidPlan(raw)
        }
        let parsed = parseSteps(stepsArray)
        guard !parsed.isEmpty else { throw PlannerError.invalidPlan(raw) }
        return parsed
    }

    public func finalAnswer(goal: String, steps: [PlanStep], deliverables: [String]) async throws -> String {
        try await complete(PromptBuilder.finalAnswer(goal: goal, steps: steps, deliverables: deliverables), jsonMode: false)
    }

    private func parseSteps(_ steps: [Any]) -> [PlanStep] {
        var result: [PlanStep] = []
        for (index, item) in steps.enumerated() {
            guard let step = JSONObject(item) else { continue }
            let actionObject = step.object("action")
            result.append(
                PlanStep(
                    title: step.string("title") ?? "Step \(index + 1)",
                    detail: step.string("detail") ?? "",
                    expectedOutcome: step.string("expected_outcome") ?? "",
                    actionKind: actionObject?.string("kind").flatMap(ActionKind.init(rawValue:)),
                    plannedParameters: actionObject?.stringMap("parameters") ?? [:]
                )
            )
        }
        return result
    }

    private func complete(_ prompt: String, jsonMode: Bool) async throws -> String {
        let request = ChatRequest(
            model: settings.model,
            messages: [
                ChatMessage(role: .system, text: systemPrompt),
                ChatMessage(role: .user, text: prompt)
            ],
            temperature: jsonMode ? min(settings.temperature, 0.4) : settings.temperature,
            maxTokens: settings.maxTokens,
            jsonMode: jsonMode
        )
        var text = ""
        for try await event in client.streamChat(request) {
            switch event {
            case .delta(let chunk):
                text += chunk
                if !jsonMode { onDelta(chunk) }
            case .completed(let full):
                if text.isEmpty { text = full }
            case .usage:
                break
            }
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LLMError.emptyResponse
        }
        return text
    }
}
