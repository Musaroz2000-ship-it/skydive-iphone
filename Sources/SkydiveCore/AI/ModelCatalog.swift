import Foundation

/// Curated starting points. They are real model IDs, but the catalog in the app is refreshed from
/// the provider's `/models` endpoint whenever a key is present, so this list only seeds the UI
/// before the first successful fetch.
public enum ModelCatalog {
    public static let curated: [LLMModelDescriptor] = [
        LLMModelDescriptor(
            id: "meta-llama/llama-3.3-70b-instruct:free",
            name: "Llama 3.3 70B Instruct (free)",
            provider: .openRouter,
            contextLength: 65536,
            isFree: true,
            supportsVision: false
        ),
        LLMModelDescriptor(
            id: "deepseek/deepseek-chat-v3-0324:free",
            name: "DeepSeek V3 0324 (free)",
            provider: .openRouter,
            contextLength: 163840,
            isFree: true,
            supportsVision: false
        ),
        LLMModelDescriptor(
            id: "qwen/qwen2.5-vl-72b-instruct:free",
            name: "Qwen2.5 VL 72B (free, vision)",
            provider: .openRouter,
            contextLength: 32768,
            isFree: true,
            supportsVision: true
        ),
        LLMModelDescriptor(
            id: "meta/llama-3.2-11b-vision-instruct",
            name: "Llama 3.2 11B Vision (NVIDIA NIM)",
            provider: .nvidia,
            contextLength: 131072,
            isFree: true,
            supportsVision: true
        ),
        LLMModelDescriptor(
            id: "meta/llama-3.3-70b-instruct",
            name: "Llama 3.3 70B (NVIDIA NIM)",
            provider: .nvidia,
            contextLength: 131072,
            isFree: true,
            supportsVision: false
        )
    ]

    public static func curated(for provider: LLMProviderID) -> [LLMModelDescriptor] {
        curated.filter { $0.provider == provider }
    }

    public static func merge(fetched: [LLMModelDescriptor], provider: LLMProviderID) -> [LLMModelDescriptor] {
        var seen = Set<String>()
        var result: [LLMModelDescriptor] = []
        for model in fetched where !seen.contains(model.id) {
            seen.insert(model.id)
            result.append(model)
        }
        for model in curated(for: provider) where !seen.contains(model.id) {
            seen.insert(model.id)
            result.append(model)
        }
        return result
    }

    public static func fallbackModel(for provider: LLMProviderID) -> String {
        curated(for: provider).first?.id ?? AgentSettings.default.model
    }
}
