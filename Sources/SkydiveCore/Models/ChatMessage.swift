import Foundation

public enum ChatRole: String, Codable, Sendable {
    case system
    case user
    case assistant
}

public struct ChatMessage: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var role: ChatRole
    public var text: String
    public var imageBase64JPEG: String?
    public var createdAt: Date
    public var isError: Bool

    public init(
        id: String = UUID().uuidString,
        role: ChatRole,
        text: String,
        imageBase64JPEG: String? = nil,
        createdAt: Date = Date(),
        isError: Bool = false
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.imageBase64JPEG = imageBase64JPEG
        self.createdAt = createdAt
        self.isError = isError
    }
}

public struct ChatRequest: Sendable {
    public var model: String
    public var messages: [ChatMessage]
    public var temperature: Double
    public var maxTokens: Int
    public var jsonMode: Bool

    public init(
        model: String,
        messages: [ChatMessage],
        temperature: Double = 0.2,
        maxTokens: Int = 1500,
        jsonMode: Bool = false
    ) {
        self.model = model
        self.messages = messages
        self.temperature = temperature
        self.maxTokens = maxTokens
        self.jsonMode = jsonMode
    }
}

public enum ChatStreamEvent: Sendable {
    case delta(String)
    case usage(inputTokens: Int, outputTokens: Int)
    case completed(fullText: String)
}

public enum LLMError: LocalizedError, Sendable {
    case missingAPIKey(provider: String)
    case invalidURL(String)
    case http(status: Int, body: String)
    case decoding(String)
    case transport(String)
    case cancelled
    case emptyResponse

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey(let provider):
            return "No API key stored for \(provider). Open Models and save your key."
        case .invalidURL(let url):
            return "Invalid endpoint URL: \(url)"
        case .http(let status, let body):
            let trimmed = TextSanitizer.truncate(TextSanitizer.sanitize(body), limit: 400)
            return "Provider returned HTTP \(status): \(trimmed)"
        case .decoding(let detail):
            return "Could not decode the provider response: \(detail)"
        case .transport(let detail):
            return "Network error: \(detail)"
        case .cancelled:
            return "Request cancelled"
        case .emptyResponse:
            return "Provider returned an empty response"
        }
    }
}
