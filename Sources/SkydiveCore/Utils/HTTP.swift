import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// `URLSession.data(for:)` is not available in every swift-corelibs-foundation build, so the
/// async wrapper is provided here and used by every HTTP client in the package.
public enum HTTPTransport {
    public static func data(for request: URLRequest, session: URLSession) async throws -> (Data, URLResponse) {
        #if canImport(Darwin)
        return try await session.data(for: request)
        #else
        return try await withCheckedThrowingContinuation { continuation in
            let task = session.dataTask(with: request) { data, response, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let response else {
                    continuation.resume(throwing: URLError(.badServerResponse))
                    return
                }
                continuation.resume(returning: (data ?? Data(), response))
            }
            task.resume()
        }
        #endif
    }
}
