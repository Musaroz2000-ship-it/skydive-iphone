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
            return L10n.t(
                "Нет API-ключа для \(provider). Откройте «Модели» и сохраните ключ.",
                "No API key stored for \(provider). Open Models and save your key."
            )
        case .invalidURL(let url):
            return L10n.t("Некорректный адрес API: \(url)", "Invalid endpoint URL: \(url)")
        case .http(let status, let body):
            let trimmed = TextSanitizer.truncate(TextSanitizer.sanitize(body), limit: 400)
            return L10n.t(
                "Провайдер вернул HTTP \(status): \(trimmed)",
                "Provider returned HTTP \(status): \(trimmed)"
            )
        case .decoding(let detail):
            return L10n.t(
                "Не удалось разобрать ответ провайдера: \(detail)",
                "Could not decode the provider response: \(detail)"
            )
        case .transport(let detail):
            return L10n.t("Ошибка сети: \(detail)", "Network error: \(detail)")
        case .cancelled:
            return L10n.t("Запрос отменён", "Request cancelled")
        case .emptyResponse:
            return L10n.t("Провайдер вернул пустой ответ", "Provider returned an empty response")
        }
    }
}
