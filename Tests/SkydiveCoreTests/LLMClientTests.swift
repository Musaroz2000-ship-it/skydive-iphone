import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import SkydiveCore

final class StubURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (Int, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (status, data) = try handler(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 4096
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let read = stream.read(buffer, maxLength: bufferSize)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
}

final class LLMClientTests: XCTestCase {
    private var session: URLSession!

    override func setUp() {
        super.setUp()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        session = URLSession(configuration: configuration)
        StubURLProtocol.handler = nil
    }

    private func makeClient(provider: LLMProviderID = .custom, key: String = "test-key") -> OpenAICompatibleClient {
        OpenAICompatibleClient(
            provider: provider,
            baseURL: URL(string: "https://stub.local/v1")!,
            apiKey: key,
            session: session
        )
    }

    func testRequestCarriesModelMessagesAndImage() throws {
        let request = ChatRequest(
            model: "vision-model",
            messages: [
                ChatMessage(role: .system, text: "system"),
                ChatMessage(role: .user, text: "what is this?", imageBase64JPEG: "AAAA")
            ],
            temperature: 0.1,
            maxTokens: 128,
            jsonMode: true
        )
        let urlRequest = try makeClient().makeURLRequest(request)
        XCTAssertEqual(urlRequest.url?.absoluteString, "https://stub.local/v1/chat/completions")
        XCTAssertEqual(urlRequest.value(forHTTPHeaderField: "Authorization"), "Bearer test-key")
        let body = try JSONSerialization.jsonObject(with: StubURLProtocol.body(of: urlRequest)) as? [String: Any]
        XCTAssertEqual(body?["model"] as? String, "vision-model")
        XCTAssertEqual(body?["stream"] as? Bool, true)
        XCTAssertEqual((body?["response_format"] as? [String: Any])?["type"] as? String, "json_object")
        let messages = body?["messages"] as? [[String: Any]]
        XCTAssertEqual(messages?.count, 2)
        let userContent = messages?.last?["content"] as? [[String: Any]]
        XCTAssertEqual(userContent?.count, 2)
        XCTAssertEqual(userContent?.first?["type"] as? String, "text")
        let imageURL = (userContent?.last?["image_url"] as? [String: Any])?["url"] as? String
        XCTAssertEqual(imageURL, "data:image/jpeg;base64,AAAA")
    }

    func testStreamingParsesDeltasAndCompletion() async throws {
        let sse = """
        data: {"choices":[{"delta":{"content":"Hel"}}]}

        data: {"choices":[{"delta":{"content":"lo"}}]}

        data: {"choices":[{"delta":{},"finish_reason":"stop"}]}

        data: [DONE]

        """
        StubURLProtocol.handler = { _ in (200, Data(sse.utf8)) }
        var text = ""
        var completed: String?
        for try await event in makeClient().streamChat(ChatRequest(model: "m", messages: [ChatMessage(role: .user, text: "hi")])) {
            switch event {
            case .delta(let chunk): text += chunk
            case .completed(let full): completed = full
            case .usage: break
            }
        }
        XCTAssertEqual(text, "Hello")
        XCTAssertEqual(completed, "Hello")
    }

    func testHTTPErrorSurfacesStatusAndBody() async {
        StubURLProtocol.handler = { _ in (401, Data("{\"error\":\"invalid key\"}".utf8)) }
        do {
            for try await _ in makeClient().streamChat(ChatRequest(model: "m", messages: [ChatMessage(role: .user, text: "hi")])) {}
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("401"))
        }
    }

    func testModelListParsingMarksFreeAndVisionModels() async throws {
        let payload = """
        {"data":[
          {"id":"free/model:free","name":"Free Model","context_length":8192,"pricing":{"prompt":"0","completion":"0"}},
          {"id":"paid/model","name":"Paid Model","context_length":128000,"pricing":{"prompt":"0.000003","completion":"0.000006"}},
          {"id":"paid/qwen2.5-vl-72b","name":"Vision Model","pricing":{"prompt":"0.00001"}}
        ]}
        """
        StubURLProtocol.handler = { _ in (200, Data(payload.utf8)) }
        let models = try await makeClient().listModels()
        XCTAssertEqual(models.count, 3)
        XCTAssertEqual(models.first?.isFree, true)
        XCTAssertEqual(models.first?.id, "free/model:free")
        XCTAssertEqual(models.first?.contextLength, 8192)
        XCTAssertTrue(models.contains { $0.id == "paid/qwen2.5-vl-72b" && $0.supportsVision })
        XCTAssertFalse(models.contains { $0.id == "paid/model" && $0.supportsVision })
    }

    func testFactoryRequiresKeyForHostedProviders() {
        var settings = AgentSettings.default
        settings.provider = .openRouter
        XCTAssertThrowsError(try LLMClientFactory.make(settings: settings, apiKey: "  "))
        settings.provider = .custom
        settings.customBaseURL = "http://127.0.0.1:8080/v1"
        XCTAssertNoThrow(try LLMClientFactory.make(settings: settings, apiKey: ""))
    }

    func testFactoryRejectsInvalidBaseURL() {
        var settings = AgentSettings.default
        settings.provider = .custom
        settings.customBaseURL = "not a url"
        XCTAssertThrowsError(try LLMClientFactory.make(settings: settings, apiKey: ""))
    }
}
