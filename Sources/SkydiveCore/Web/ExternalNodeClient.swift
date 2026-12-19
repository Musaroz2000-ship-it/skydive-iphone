import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Client for the optional Mac execution node (`mac-node/skydive_node.py`). The node is the only
/// supported way to send real taps into other iOS apps, because iOS itself has no public API for
/// that. Everything the node does is explicitly requested by the user and confirmed per action.
public struct ExternalNodeClient: Sendable {
    public let baseURL: URL
    public let token: String
    public let session: URLSession
    public let timeout: TimeInterval

    public init(baseURL: URL, token: String = "", session: URLSession = .shared, timeout: TimeInterval = 12) {
        self.baseURL = baseURL
        self.token = token
        self.session = session
        self.timeout = timeout
    }

    public struct NodeError: LocalizedError, Sendable {
        public var message: String
        public var errorDescription: String? { message }
    }

    public func health() async -> Bool {
        guard let url = URL(string: baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/health") else { return false }
        var request = URLRequest(url: url)
        request.timeoutInterval = 4
        if !token.isEmpty {
            request.setValue(token, forHTTPHeaderField: "X-Skydive-Token")
        }
        do {
            let (data, response) = try await HTTPTransport.data(for: request, session: session)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return false }
            let object = JSONObject(try? JSONSerialization.jsonObject(with: data))
            return object?.bool("ok") ?? false
        } catch {
            return false
        }
    }

    public func launch(bundleID: String) async throws {
        _ = try await post("/launch", body: ["bundle_id": bundleID])
    }

    public func tap(x: Double, y: Double) async throws {
        _ = try await post("/tap", body: ["x": x, "y": y])
    }

    public func type(text: String) async throws {
        _ = try await post("/type", body: ["text": text])
    }

    public func swipe(direction: String) async throws {
        _ = try await post("/swipe", body: ["direction": direction])
    }

    public func screenshotBase64() async throws -> String? {
        let object = try await post("/screenshot", body: [:])
        return object.string("image_base64")
    }

    private func post(_ path: String, body: [String: Any]) async throws -> JSONObject {
        let trimmed = baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: trimmed + path) else {
            throw NodeError(message: "Invalid node URL: \(baseURL.absoluteString)")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !token.isEmpty {
            request.setValue(token, forHTTPHeaderField: "X-Skydive-Token")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        do {
            let (data, response) = try await HTTPTransport.data(for: request, session: session)
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            guard (200..<300).contains(status) else {
                let text = String(data: data, encoding: .utf8) ?? ""
                throw NodeError(message: "Mac node returned HTTP \(status): \(TextSanitizer.truncate(TextSanitizer.sanitize(text), limit: 300))")
            }
            guard let object = JSONObject(try? JSONSerialization.jsonObject(with: data)) else {
                throw NodeError(message: "Mac node returned an unreadable response")
            }
            if let ok = object.bool("ok"), ok == false {
                throw NodeError(message: object.string("error") ?? "Mac node reported a failure")
            }
            return object
        } catch let error as NodeError {
            throw error
        } catch {
            throw NodeError(message: "Mac node unreachable: \(error.localizedDescription)")
        }
    }
}
