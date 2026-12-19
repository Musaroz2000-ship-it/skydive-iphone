import Foundation

public struct ObservationRequest: Sendable {
    public var includeImage: Bool
    public var preferScreenCapture: Bool
    public var maxTextCharacters: Int

    public init(includeImage: Bool = false, preferScreenCapture: Bool = true, maxTextCharacters: Int = 6000) {
        self.includeImage = includeImage
        self.preferScreenCapture = preferScreenCapture
        self.maxTextCharacters = maxTextCharacters
    }
}

public protocol ActionExecuting: Sendable {
    func observe(_ request: ObservationRequest) async throws -> Observation
    func perform(_ action: ActionRequest) async throws -> ActionResult
    func capabilitySnapshot() async -> DeviceCapabilitySnapshot
}

public enum ExecutorError: LocalizedError, Sendable {
    case unavailable(String)
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .unavailable(let reason): return reason
        case .failed(let reason): return reason
        }
    }
}
