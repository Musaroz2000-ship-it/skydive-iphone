import Foundation

public enum LogLevel: String, Codable, Sendable {
    case debug
    case info
    case warning
    case error
}

public struct ConfirmationRequest: Identifiable, Sendable {
    public var id: String
    public var title: String
    public var detail: String
    public var action: ActionRequest?

    public init(id: String = UUID().uuidString, title: String, detail: String, action: ActionRequest? = nil) {
        self.id = id
        self.title = title
        self.detail = detail
        self.action = action
    }
}

/// Everything the UI needs to render a live agent run. The engine never touches UIKit.
public enum AgentEvent: Sendable {
    case started(taskID: String, goal: String)
    case phase(TaskPhase)
    case planUpdated([PlanStep])
    case stepUpdated(PlanStep)
    case observation(Observation)
    case actionStarted(ActionRequest)
    case actionFinished(ActionRequest, ActionResult)
    case assistantChunk(String)
    case assistantMessage(String)
    case confirmationRequested(ConfirmationRequest)
    case confirmationResolved(id: String, approved: Bool)
    case log(LogLevel, String)
    case finished(TaskOutcome)
}

public struct AuditEvent: Codable, Identifiable, Sendable {
    public enum Category: String, Codable, Sendable {
        case action
        case policy
        case confirmation
        case network
        case permission
        case system
    }

    public var id: String
    public var timestamp: Date
    public var category: Category
    public var message: String
    public var taskID: String?

    public init(id: String = UUID().uuidString, timestamp: Date = Date(), category: Category, message: String, taskID: String? = nil) {
        self.id = id
        self.timestamp = timestamp
        self.category = category
        self.message = message
        self.taskID = taskID
    }
}
