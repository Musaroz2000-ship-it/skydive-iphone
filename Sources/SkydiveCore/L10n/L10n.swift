import Foundation

/// Languages the app ships with. Russian is the default; English stays available for the model
/// prompts and for users who switch it in Settings.
public enum AppLanguage: String, Codable, CaseIterable, Sendable {
    case ru
    case en

    public var displayName: String {
        switch self {
        case .ru: return "Русский"
        case .en: return "English"
        }
    }

    public var localeIdentifier: String {
        switch self {
        case .ru: return "ru-RU"
        case .en: return "en-US"
        }
    }

    /// Directive appended to every system prompt so answers, step titles and summaries come back in
    /// the user's language while code, URLs, JSON and identifiers stay untouched.
    public var promptDirective: String {
        switch self {
        case .ru:
            return """
            Отвечай только на русском языке. Названия действий (kind), ключи JSON, код, URL, имена API, \
            библиотек и системные идентификаторы оставляй без изменений. Числа и даты пиши по-русски.
            """
        case .en:
            return """
            Always answer in English. Keep action kinds, JSON keys, code, URLs, API and library names and \
            system identifiers unchanged.
            """
        }
    }
}

/// Tiny two-string localizer. `L10n.t(ru:en:)` keeps both variants next to the code that uses them,
/// which avoids resource files that SwiftPM cannot load in unit tests.
public enum L10n {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var stored: AppLanguage = .ru

    public static var language: AppLanguage {
        get {
            lock.lock(); defer { lock.unlock() }
            return stored
        }
        set {
            lock.lock()
            stored = newValue
            lock.unlock()
        }
    }

    public static var isRussian: Bool { language == .ru }

    public static func t(_ ru: String, _ en: String) -> String {
        language == .ru ? ru : en
    }
}
