import Foundation

public struct AgentSettings: Codable, Equatable, Sendable {
    public var provider: LLMProviderID
    public var model: String
    public var customBaseURL: String
    public var temperature: Double
    public var maxTokens: Int
    public var maxSteps: Int
    public var maxReplans: Int
    public var sendScreenImages: Bool
    public var autoApproveLowRisk: Bool
    public var speakAnswers: Bool
    public var speechRate: Double
    public var externalNodeEnabled: Bool
    public var externalNodeURL: String
    public var externalBundleID: String
    public var backgroundAutomationEnabled: Bool
    public var searchEngine: SearchEngine
    public var systemPromptExtra: String
    public var language: AppLanguage
    public var autoTranslateAnswers: Bool

    public enum SearchEngine: String, Codable, CaseIterable, Sendable {
        case duckduckgo
        case bing
        case google

        public var displayName: String {
            switch self {
            case .duckduckgo: return "DuckDuckGo"
            case .bing: return "Bing"
            case .google: return "Google"
            }
        }

        public func searchURL(query: String) -> URL? {
            let encoded = query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? query
            let raw: String
            switch self {
            case .duckduckgo: raw = "https://duckduckgo.com/?q=\(encoded)&ia=web"
            case .bing: raw = "https://www.bing.com/search?q=\(encoded)"
            case .google: raw = "https://www.google.com/search?q=\(encoded)"
            }
            return URL(string: raw)
        }
    }

    public static let `default` = AgentSettings(
        provider: .openRouter,
        model: "meta-llama/llama-3.3-70b-instruct:free",
        customBaseURL: "",
        temperature: 0.2,
        maxTokens: 1800,
        maxSteps: 24,
        maxReplans: 3,
        sendScreenImages: false,
        autoApproveLowRisk: true,
        speakAnswers: true,
        speechRate: 0.48,
        externalNodeEnabled: false,
        externalNodeURL: "http://127.0.0.1:8100",
        externalBundleID: "com.apple.mobilesafari",
        backgroundAutomationEnabled: false,
        searchEngine: .duckduckgo,
        systemPromptExtra: "",
        language: .ru,
        autoTranslateAnswers: true
    )

    public init(
        provider: LLMProviderID,
        model: String,
        customBaseURL: String,
        temperature: Double,
        maxTokens: Int,
        maxSteps: Int,
        maxReplans: Int,
        sendScreenImages: Bool,
        autoApproveLowRisk: Bool,
        speakAnswers: Bool,
        speechRate: Double,
        externalNodeEnabled: Bool,
        externalNodeURL: String,
        externalBundleID: String,
        backgroundAutomationEnabled: Bool,
        searchEngine: SearchEngine,
        systemPromptExtra: String,
        language: AppLanguage = .ru,
        autoTranslateAnswers: Bool = true
    ) {
        self.provider = provider
        self.model = model
        self.customBaseURL = customBaseURL
        self.temperature = temperature
        self.maxTokens = maxTokens
        self.maxSteps = maxSteps
        self.maxReplans = maxReplans
        self.sendScreenImages = sendScreenImages
        self.autoApproveLowRisk = autoApproveLowRisk
        self.speakAnswers = speakAnswers
        self.speechRate = speechRate
        self.externalNodeEnabled = externalNodeEnabled
        self.externalNodeURL = externalNodeURL
        self.externalBundleID = externalBundleID
        self.backgroundAutomationEnabled = backgroundAutomationEnabled
        self.searchEngine = searchEngine
        self.systemPromptExtra = systemPromptExtra
        self.language = language
        self.autoTranslateAnswers = autoTranslateAnswers
    }

    /// Settings saved by an older build do not contain the newer keys, so every field is decoded
    /// leniently and falls back to the current default instead of wiping the user's configuration.
    public init(from decoder: Decoder) throws {
        let defaults = AgentSettings.default
        let container = try decoder.container(keyedBy: CodingKeys.self)
        provider = try container.decodeIfPresent(LLMProviderID.self, forKey: .provider) ?? defaults.provider
        model = try container.decodeIfPresent(String.self, forKey: .model) ?? defaults.model
        customBaseURL = try container.decodeIfPresent(String.self, forKey: .customBaseURL) ?? defaults.customBaseURL
        temperature = try container.decodeIfPresent(Double.self, forKey: .temperature) ?? defaults.temperature
        maxTokens = try container.decodeIfPresent(Int.self, forKey: .maxTokens) ?? defaults.maxTokens
        maxSteps = try container.decodeIfPresent(Int.self, forKey: .maxSteps) ?? defaults.maxSteps
        maxReplans = try container.decodeIfPresent(Int.self, forKey: .maxReplans) ?? defaults.maxReplans
        sendScreenImages = try container.decodeIfPresent(Bool.self, forKey: .sendScreenImages) ?? defaults.sendScreenImages
        autoApproveLowRisk = try container.decodeIfPresent(Bool.self, forKey: .autoApproveLowRisk) ?? defaults.autoApproveLowRisk
        speakAnswers = try container.decodeIfPresent(Bool.self, forKey: .speakAnswers) ?? defaults.speakAnswers
        speechRate = try container.decodeIfPresent(Double.self, forKey: .speechRate) ?? defaults.speechRate
        externalNodeEnabled = try container.decodeIfPresent(Bool.self, forKey: .externalNodeEnabled) ?? defaults.externalNodeEnabled
        externalNodeURL = try container.decodeIfPresent(String.self, forKey: .externalNodeURL) ?? defaults.externalNodeURL
        externalBundleID = try container.decodeIfPresent(String.self, forKey: .externalBundleID) ?? defaults.externalBundleID
        backgroundAutomationEnabled = try container.decodeIfPresent(Bool.self, forKey: .backgroundAutomationEnabled) ?? defaults.backgroundAutomationEnabled
        searchEngine = try container.decodeIfPresent(SearchEngine.self, forKey: .searchEngine) ?? defaults.searchEngine
        systemPromptExtra = try container.decodeIfPresent(String.self, forKey: .systemPromptExtra) ?? defaults.systemPromptExtra
        language = try container.decodeIfPresent(AppLanguage.self, forKey: .language) ?? defaults.language
        autoTranslateAnswers = try container.decodeIfPresent(Bool.self, forKey: .autoTranslateAnswers) ?? defaults.autoTranslateAnswers
    }

    public var baseURL: String {
        provider == .custom ? customBaseURL : provider.defaultBaseURL
    }

    public var sanitized: AgentSettings {
        var copy = self
        copy.maxSteps = min(max(copy.maxSteps, 1), 80)
        copy.maxReplans = min(max(copy.maxReplans, 0), 8)
        copy.maxTokens = min(max(copy.maxTokens, 256), 16000)
        copy.temperature = min(max(copy.temperature, 0), 1.5)
        return copy
    }
}

public protocol KeyValueStore: AnyObject, Sendable {
    func data(forKey key: String) -> Data?
    func set(_ data: Data?, forKey key: String)
}

public final class InMemoryKeyValueStore: KeyValueStore, @unchecked Sendable {
    private var storage: [String: Data] = [:]
    private let lock = NSLock()

    public init() {}

    public func data(forKey key: String) -> Data? {
        lock.lock(); defer { lock.unlock() }
        return storage[key]
    }

    public func set(_ data: Data?, forKey key: String) {
        lock.lock(); defer { lock.unlock() }
        storage[key] = data
    }
}

public final class SettingsStore: @unchecked Sendable {
    private let store: KeyValueStore
    private let key: String
    private let lock = NSLock()
    private var cached: AgentSettings

    public init(store: KeyValueStore, key: String = "agent.settings.v1") {
        self.store = store
        self.key = key
        if let data = store.data(forKey: key), let decoded = try? JSONCoding.decode(AgentSettings.self, from: data) {
            self.cached = decoded
        } else {
            self.cached = .default
        }
    }

    public var settings: AgentSettings {
        lock.lock(); defer { lock.unlock() }
        return cached
    }

    public func update(_ transform: (inout AgentSettings) -> Void) {
        lock.lock()
        var copy = cached
        transform(&copy)
        cached = copy.sanitized
        let data = try? JSONCoding.encode(cached)
        lock.unlock()
        store.set(data, forKey: key)
    }

    public func replace(_ settings: AgentSettings) {
        lock.lock()
        cached = settings.sanitized
        let data = try? JSONCoding.encode(cached)
        lock.unlock()
        store.set(data, forKey: key)
    }
}
