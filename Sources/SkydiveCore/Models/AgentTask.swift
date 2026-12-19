import Foundation

public enum StepStatus: String, Codable, Sendable {
    case pending
    case running
    case succeeded
    case failed
    case skipped
    case cancelled
    case needsConfirmation
}

public struct PlanStep: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var detail: String
    public var expectedOutcome: String
    public var status: StepStatus
    public var attempts: Int
    public var resultSummary: String?
    public var actionKind: ActionKind?
    public var plannedParameters: [String: String]

    public init(
        id: String = UUID().uuidString,
        title: String,
        detail: String = "",
        expectedOutcome: String = "",
        status: StepStatus = .pending,
        attempts: Int = 0,
        resultSummary: String? = nil,
        actionKind: ActionKind? = nil,
        plannedParameters: [String: String] = [:]
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.expectedOutcome = expectedOutcome
        self.status = status
        self.attempts = attempts
        self.resultSummary = resultSummary
        self.actionKind = actionKind
        self.plannedParameters = plannedParameters
    }
}

public enum TaskPhase: String, Codable, Sendable {
    case idle
    case planning
    case observing
    case analyzing
    case acting
    case verifying
    case replanning
    case waitingForUser
    case finished
    case failed
    case cancelled

    public var displayName: String {
        switch self {
        case .idle: return L10n.t("Готов", "Idle")
        case .planning: return L10n.t("Планирование", "Planning")
        case .observing: return L10n.t("Смотрю экран", "Observing screen")
        case .analyzing: return L10n.t("Анализ", "Analyzing")
        case .acting: return L10n.t("Выполняю действие", "Acting")
        case .verifying: return L10n.t("Проверяю результат", "Verifying result")
        case .replanning: return L10n.t("Перепланирование", "Replanning")
        case .waitingForUser: return L10n.t("Жду вашего ответа", "Waiting for you")
        case .finished: return L10n.t("Готово", "Finished")
        case .failed: return L10n.t("Ошибка", "Failed")
        case .cancelled: return L10n.t("Остановлено", "Stopped")
        }
    }
}

public struct AgentTask: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var goal: String
    public var createdAt: Date
    public var allowScreenImages: Bool

    public init(id: String = UUID().uuidString, goal: String, createdAt: Date = Date(), allowScreenImages: Bool = false) {
        self.id = id
        self.goal = goal
        self.createdAt = createdAt
        self.allowScreenImages = allowScreenImages
    }
}

public enum TaskOutcomeStatus: String, Codable, Sendable {
    case completed
    case failed
    case cancelled
    case blocked
}

public struct TaskOutcome: Codable, Sendable {
    public var status: TaskOutcomeStatus
    public var summary: String
    public var steps: [PlanStep]
    public var deliverables: [String]
    public var errorMessage: String?

    public init(
        status: TaskOutcomeStatus,
        summary: String,
        steps: [PlanStep] = [],
        deliverables: [String] = [],
        errorMessage: String? = nil
    ) {
        self.status = status
        self.summary = summary
        self.steps = steps
        self.deliverables = deliverables
        self.errorMessage = errorMessage
    }

    public var succeeded: Bool { status == .completed }
}

public struct StepRecord: Codable, Sendable {
    public var stepID: String
    public var title: String
    public var actionSummary: String
    public var status: StepStatus
    public var observationDigest: String
    public var verification: String

    public init(stepID: String, title: String, actionSummary: String, status: StepStatus, observationDigest: String, verification: String) {
        self.stepID = stepID
        self.title = title
        self.actionSummary = actionSummary
        self.status = status
        self.observationDigest = observationDigest
        self.verification = verification
    }
}

public struct TaskRecord: Codable, Identifiable, Sendable {
    public var id: String
    public var goal: String
    public var status: TaskOutcomeStatus
    public var summary: String
    public var startedAt: Date
    public var finishedAt: Date
    public var steps: [PlanStep]
    public var deliverables: [String]

    public init(
        id: String,
        goal: String,
        status: TaskOutcomeStatus,
        summary: String,
        startedAt: Date,
        finishedAt: Date,
        steps: [PlanStep],
        deliverables: [String]
    ) {
        self.id = id
        self.goal = goal
        self.status = status
        self.summary = summary
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.steps = steps
        self.deliverables = deliverables
    }
}
