import Foundation

public enum LLMProviderID: String, Codable, CaseIterable, Identifiable, Sendable {
    case openRouter
    case nvidia
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .openRouter: return "OpenRouter"
        case .nvidia: return "NVIDIA NIM"
        case .custom: return "Custom (OpenAI-compatible)"
        }
    }

    public var defaultBaseURL: String {
        switch self {
        case .openRouter: return "https://openrouter.ai/api/v1"
        case .nvidia: return "https://integrate.api.nvidia.com/v1"
        case .custom: return ""
        }
    }

    public var keychainAccount: String { "llm-key-\(rawValue)" }

    public var docsURL: String {
        switch self {
        case .openRouter: return "https://openrouter.ai/docs"
        case .nvidia: return "https://docs.nvidia.com/nim/"
        case .custom: return ""
        }
    }
}

public struct LLMModelDescriptor: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var provider: LLMProviderID
    public var contextLength: Int?
    public var isFree: Bool
    public var supportsVision: Bool
    public var promptPricePerMillion: Double?

    public init(
        id: String,
        name: String,
        provider: LLMProviderID,
        contextLength: Int? = nil,
        isFree: Bool = false,
        supportsVision: Bool = false,
        promptPricePerMillion: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.provider = provider
        self.contextLength = contextLength
        self.isFree = isFree
        self.supportsVision = supportsVision
        self.promptPricePerMillion = promptPricePerMillion
    }

    public var subtitle: String {
        var parts: [String] = []
        if isFree { parts.append("free") }
        if supportsVision { parts.append("vision") }
        if let context = contextLength { parts.append("\(context / 1000)k ctx") }
        return parts.joined(separator: " · ")
    }
}

/// Vision support is not exposed consistently by every OpenAI-compatible gateway, so the catalog
/// uses a documented naming heuristic and marks the flag as inferred in the UI.
public enum VisionModelHeuristic {
    private static let markers = [
        "vision", "-vl", "vl-", "llava", "pixtral", "qwen2-vl", "qwen2.5-vl", "gemini",
        "gpt-4o", "gpt-4.1", "claude-3", "claude-4", "llama-3.2-11b", "llama-3.2-90b",
        "llama-4", "internvl", "minicpm-v", "molmo", "phi-3.5-vision", "phi-4-multimodal"
    ]

    public static func supportsVision(modelID: String) -> Bool {
        let lowered = modelID.lowercased()
        return markers.contains { lowered.contains($0) }
    }
}
