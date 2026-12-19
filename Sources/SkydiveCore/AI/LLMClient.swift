import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public protocol LLMClient: Sendable {
    var provider: LLMProviderID { get }
    func streamChat(_ request: ChatRequest) -> AsyncThrowingStream<ChatStreamEvent, Error>
    func listModels() async throws -> [LLMModelDescriptor]
}

public enum LLMClientFactory {
    /// One session for the whole app. A fresh `URLSession` per message throws away the TLS
    /// connection pool, which used to add a full handshake to every single answer.
    public static let sharedSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 180
        configuration.timeoutIntervalForResource = 600
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpMaximumConnectionsPerHost = 4
        #if canImport(Darwin)
        configuration.waitsForConnectivity = false
        #endif
        return URLSession(configuration: configuration)
    }()

    public static func make(settings: AgentSettings, apiKey: String, session: URLSession = LLMClientFactory.sharedSession) throws -> LLMClient {
        let rawBase = settings.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawBase.isEmpty else { throw LLMError.invalidURL("(empty base URL)") }
        guard let url = URL(string: rawBase), url.scheme != nil, url.host != nil else {
            throw LLMError.invalidURL(rawBase)
        }
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedKey.isEmpty && settings.provider != .custom {
            throw LLMError.missingAPIKey(provider: settings.provider.displayName)
        }
        var headers: [String: String] = [:]
        if settings.provider == .openRouter {
            headers["HTTP-Referer"] = "https://github.com/Musaroz2000-ship-it/skydive-iphone"
            headers["X-Title"] = "Skydive iPhone"
        }
        return OpenAICompatibleClient(
            provider: settings.provider,
            baseURL: url,
            apiKey: trimmedKey,
            session: session,
            extraHeaders: headers
        )
    }
}

public struct OpenAICompatibleClient: LLMClient {
    public let provider: LLMProviderID
    public let baseURL: URL
    public let apiKey: String
    public let session: URLSession
    public let extraHeaders: [String: String]

    public init(
        provider: LLMProviderID,
        baseURL: URL,
        apiKey: String,
        session: URLSession = .shared,
        extraHeaders: [String: String] = [:]
    ) {
        self.provider = provider
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.session = session
        self.extraHeaders = extraHeaders
    }

    public func endpoint(_ path: String) -> URL {
        baseURL.appendingPathComponent(path)
    }

    // MARK: - Requests

    func makeURLRequest(_ request: ChatRequest) throws -> URLRequest {
        var urlRequest = URLRequest(url: endpoint("chat/completions"))
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = 180
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if !apiKey.isEmpty {
            urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        for (key, value) in extraHeaders {
            urlRequest.setValue(value, forHTTPHeaderField: key)
        }
        var body: [String: Any] = [
            "model": request.model,
            "messages": Self.wireMessages(request.messages),
            "stream": true,
            "temperature": request.temperature,
            "max_tokens": request.maxTokens
        ]
        if request.jsonMode {
            body["response_format"] = ["type": "json_object"]
        }
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        return urlRequest
    }

    static func wireMessages(_ messages: [ChatMessage]) -> [[String: Any]] {
        messages.map { message in
            var payload: [String: Any] = ["role": message.role.rawValue]
            if let image = message.imageBase64JPEG, !image.isEmpty {
                payload["content"] = [
                    ["type": "text", "text": message.text],
                    ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(image)"]]
                ]
            } else {
                payload["content"] = message.text
            }
            return payload
        }
    }

    // MARK: - Streaming

    public func streamChat(_ request: ChatRequest) -> AsyncThrowingStream<ChatStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let urlRequest = try makeURLRequest(request)
                    #if canImport(Darwin)
                    try await runStreaming(urlRequest, continuation: continuation)
                    #else
                    try await runBuffered(urlRequest, continuation: continuation)
                    #endif
                } catch is CancellationError {
                    continuation.finish(throwing: LLMError.cancelled)
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    #if canImport(Darwin)
    private func runStreaming(_ request: URLRequest, continuation: AsyncThrowingStream<ChatStreamEvent, Error>.Continuation) async throws {
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw LLMError.transport("Non-HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            var body = ""
            for try await line in bytes.lines {
                body += line
                if body.count > 2000 { break }
            }
            throw LLMError.http(status: http.statusCode, body: body)
        }
        var parser = SSEParser()
        var fullText = ""
        var sawDone = false
        for try await line in bytes.lines {
            try Task.checkCancellation()
            let events = parser.feed(line + "\n\n")
            for event in events {
                if handle(event: event, fullText: &fullText, continuation: continuation) {
                    sawDone = true
                    break
                }
            }
            if sawDone { break }
        }
        if !sawDone {
            for event in parser.finish() {
                _ = handle(event: event, fullText: &fullText, continuation: continuation)
            }
        }
        guard !fullText.isEmpty else { throw LLMError.emptyResponse }
        continuation.yield(.completed(fullText: fullText))
        continuation.finish()
    }
    #endif

    /// Linux fallback: no `URLSession.bytes`, so the body is read whole and replayed as deltas.
    private func runBuffered(_ request: URLRequest, continuation: AsyncThrowingStream<ChatStreamEvent, Error>.Continuation) async throws {
        let (data, response) = try await HTTPTransport.data(for: request, session: session)
        guard let http = response as? HTTPURLResponse else {
            throw LLMError.transport("Non-HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw LLMError.http(status: http.statusCode, body: String(data: data, encoding: .utf8) ?? "")
        }
        var parser = SSEParser()
        var fullText = ""
        let events = parser.feed(data) + parser.finish()
        for event in events {
            if handle(event: event, fullText: &fullText, continuation: continuation) { break }
        }
        guard !fullText.isEmpty else { throw LLMError.emptyResponse }
        continuation.yield(.completed(fullText: fullText))
        continuation.finish()
    }

    /// Returns `true` when the provider sent `[DONE]`. A `finish_reason` is not treated as the end
    /// of the stream so the accumulated text is always reported once.
    private func handle(
        event: SSEEvent,
        fullText: inout String,
        continuation: AsyncThrowingStream<ChatStreamEvent, Error>.Continuation
    ) -> Bool {
        let payload = event.data.trimmingCharacters(in: .whitespacesAndNewlines)
        if payload == "[DONE]" { return true }
        guard let object = JSONObject(try? JSONSerialization.jsonObject(with: Data(payload.utf8))) else { return false }
        if let usage = object.object("usage") {
            let input = usage.int("prompt_tokens") ?? 0
            let output = usage.int("completion_tokens") ?? 0
            if input > 0 || output > 0 {
                continuation.yield(.usage(inputTokens: input, outputTokens: output))
            }
        }
        guard let choices = object.array("choices"), let first = choices.first else { return false }
        let choice = JSONObject(first)
        let deltaText = choice?.object("delta")?.string("content") ?? choice?.object("message")?.string("content")
        if let text = deltaText, !text.isEmpty {
            fullText += text
            continuation.yield(.delta(text))
        }
        return false
    }

    // MARK: - Models

    public func listModels() async throws -> [LLMModelDescriptor] {
        var request = URLRequest(url: endpoint("models"))
        request.httpMethod = "GET"
        request.timeoutInterval = 45
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        for (key, value) in extraHeaders {
            request.setValue(value, forHTTPHeaderField: key)
        }
        let (data, response) = try await HTTPTransport.data(for: request, session: session)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw LLMError.http(status: status, body: String(data: data, encoding: .utf8) ?? "")
        }
        guard let root = JSONObject(try? JSONSerialization.jsonObject(with: data)),
              let items = root.array("data") else {
            throw LLMError.decoding("missing data array in /models response")
        }
        var models: [LLMModelDescriptor] = []
        for item in items {
            guard let object = JSONObject(item), let id = object.string("id") else { continue }
            let pricing = object.object("pricing")
            let promptPrice = pricing.flatMap { Double($0.string("prompt") ?? "") }
            let isFree = (promptPrice ?? 1) == 0 || id.lowercased().contains(":free")
            let architecture = object.object("architecture")
            let modalities = architecture?.array("input_modalities") as? [String] ?? []
            let vision = VisionModelHeuristic.supportsVision(modelID: id) || modalities.contains("image")
            models.append(
                LLMModelDescriptor(
                    id: id,
                    name: object.string("name") ?? id,
                    provider: provider,
                    contextLength: object.int("context_length"),
                    isFree: isFree,
                    supportsVision: vision,
                    promptPricePerMillion: promptPrice
                )
            )
        }
        guard !models.isEmpty else { throw LLMError.emptyResponse }
        return models.sorted { lhs, rhs in
            if lhs.isFree != rhs.isFree { return lhs.isFree }
            return lhs.id < rhs.id
        }
    }
}
