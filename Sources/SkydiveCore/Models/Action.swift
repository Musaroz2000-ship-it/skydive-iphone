import Foundation

/// Every action the agent can attempt. The list is deliberately closed: the model can only
/// choose from capabilities that this build actually implements on the current device.
public enum ActionKind: String, Codable, CaseIterable, Sendable {
    case openURL
    case openApp
    case runShortcut
    case browserOpen
    case browserSearch
    case browserExtract
    case browserClick
    case browserFill
    case browserScroll
    case browserBack
    case speak
    case writeFile
    case copyToClipboard
    case askUser
    case externalLaunchApp
    case externalTap
    case externalType
    case externalSwipe
    case observe
    case finish

    public var isBrowserAction: Bool {
        switch self {
        case .browserOpen, .browserSearch, .browserExtract, .browserClick, .browserFill, .browserScroll, .browserBack:
            return true
        default:
            return false
        }
    }

    public var isExternalAction: Bool {
        switch self {
        case .externalLaunchApp, .externalTap, .externalType, .externalSwipe:
            return true
        default:
            return false
        }
    }

    public var displayName: String {
        switch self {
        case .openURL: return L10n.t("Открыть ссылку", "Open link")
        case .openApp: return L10n.t("Открыть приложение", "Open app")
        case .runShortcut: return L10n.t("Запустить ярлык", "Run shortcut")
        case .browserOpen: return L10n.t("Открыть страницу", "Open page")
        case .browserSearch: return L10n.t("Поиск в интернете", "Search the web")
        case .browserExtract: return L10n.t("Прочитать страницу", "Read page")
        case .browserClick: return L10n.t("Нажать элемент", "Click element")
        case .browserFill: return L10n.t("Заполнить поле", "Fill a field")
        case .browserScroll: return L10n.t("Прокрутить страницу", "Scroll page")
        case .browserBack: return L10n.t("Вернуться назад", "Go back")
        case .speak: return L10n.t("Произнести вслух", "Speak aloud")
        case .writeFile: return L10n.t("Записать файл", "Write a file")
        case .copyToClipboard: return L10n.t("Скопировать в буфер", "Copy to clipboard")
        case .askUser: return L10n.t("Спросить пользователя", "Ask the user")
        case .externalLaunchApp: return L10n.t("Запустить приложение на Mac", "Launch an app on the Mac")
        case .externalTap: return L10n.t("Нажатие на Mac", "Tap on the Mac")
        case .externalType: return L10n.t("Ввод текста на Mac", "Type on the Mac")
        case .externalSwipe: return L10n.t("Свайп на Mac", "Swipe on the Mac")
        case .observe: return L10n.t("Посмотреть экран", "Observe the screen")
        case .finish: return L10n.t("Завершить", "Finish")
        }
    }
}

/// The parameter contract for each action. Validation happens before an action is executed, so a
/// malformed model answer fails loudly instead of silently doing the wrong thing.
public enum ActionParameters {
    public static let url = "url"
    public static let query = "query"
    public static let appName = "app"
    public static let shortcutName = "name"
    public static let selector = "selector"
    public static let text = "text"
    public static let fieldLabel = "field"
    public static let value = "value"
    public static let path = "path"
    public static let content = "content"
    public static let message = "message"
    public static let direction = "direction"
    public static let elementID = "element_id"
    public static let elementLabel = "element_label"
    public static let scheme = "scheme"
    public static let bundleID = "bundle_id"
}

public struct ActionRequest: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var kind: ActionKind
    public var parameters: [String: String]
    public var rationale: String
    public var requiresConfirmation: Bool

    public init(
        id: String = UUID().uuidString,
        kind: ActionKind,
        parameters: [String: String] = [:],
        rationale: String = "",
        requiresConfirmation: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.parameters = parameters
        self.rationale = rationale
        self.requiresConfirmation = requiresConfirmation
    }

    public func parameter(_ key: String) -> String? {
        guard let value = parameters[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else { return nil }
        return value
    }

    /// Human readable one-liner used in the task timeline and in confirmation prompts.
    public var summary: String {
        switch kind {
        case .openURL, .browserOpen:
            return L10n.t("Открыть \(parameter(ActionParameters.url) ?? "ссылку")", "Open \(parameter(ActionParameters.url) ?? "link")")
        case .browserSearch:
            return L10n.t("Поиск «\(parameter(ActionParameters.query) ?? "")»", "Search for “\(parameter(ActionParameters.query) ?? "")”")
        case .openApp:
            return L10n.t("Открыть приложение \(parameter(ActionParameters.appName) ?? "")", "Open app \(parameter(ActionParameters.appName) ?? "")")
        case .runShortcut:
            return L10n.t("Запустить ярлык \(parameter(ActionParameters.shortcutName) ?? "")", "Run shortcut \(parameter(ActionParameters.shortcutName) ?? "")")
        case .browserExtract:
            return L10n.t("Прочитать содержимое страницы", "Read the page content")
        case .browserClick:
            let target = parameter(ActionParameters.text) ?? parameter(ActionParameters.selector) ?? parameter(ActionParameters.elementID) ?? ""
            return L10n.t("Нажать «\(target)»", "Click “\(target)”")
        case .browserFill:
            return L10n.t("Заполнить «\(parameter(ActionParameters.fieldLabel) ?? parameter(ActionParameters.selector) ?? "")»", "Fill “\(parameter(ActionParameters.fieldLabel) ?? parameter(ActionParameters.selector) ?? "")”")
        case .browserScroll:
            return L10n.t("Прокрутить \(parameter(ActionParameters.direction) ?? "вниз")", "Scroll \(parameter(ActionParameters.direction) ?? "down")")
        case .browserBack:
            return L10n.t("Вернуться на предыдущую страницу", "Go back to the previous page")
        case .speak:
            return L10n.t("Произнести ответ", "Speak the answer")
        case .writeFile:
            return L10n.t("Записать \(parameter(ActionParameters.path) ?? "файл")", "Write \(parameter(ActionParameters.path) ?? "a file")")
        case .copyToClipboard:
            return L10n.t("Скопировать в буфер обмена", "Copy to the clipboard")
        case .askUser:
            return parameter(ActionParameters.message) ?? L10n.t("Спросить пользователя", "Ask the user")
        case .externalLaunchApp:
            return L10n.t("Mac: запустить \(parameter(ActionParameters.bundleID) ?? parameter(ActionParameters.appName) ?? "")", "Mac: launch \(parameter(ActionParameters.bundleID) ?? parameter(ActionParameters.appName) ?? "")")
        case .externalTap:
            return L10n.t("Mac: нажать «\(parameter(ActionParameters.elementLabel) ?? "")»", "Mac: tap “\(parameter(ActionParameters.elementLabel) ?? "")”")
        case .externalType:
            return L10n.t("Mac: ввести текст", "Mac: type text")
        case .externalSwipe:
            return L10n.t("Mac: свайп \(parameter(ActionParameters.direction) ?? "вверх")", "Mac: swipe \(parameter(ActionParameters.direction) ?? "up")")
        case .observe:
            return L10n.t("Посмотреть экран", "Observe the screen")
        case .finish:
            return L10n.t("Завершить задачу", "Finish the task")
        }
    }

    /// Returns a message when required parameters are missing or obviously malformed. Callers run
    /// `ActionNormalizer` first, so aliases have already been folded into these canonical keys.
    public func validationError() -> String? {
        func missing(_ key: String) -> String {
            L10n.t("нет параметра «\(key)»", "missing parameter “\(key)”")
        }
        switch kind {
        case .openURL, .browserOpen:
            guard let raw = parameter(ActionParameters.url) else { return missing(ActionParameters.url) }
            return URLValidator.isWebURL(raw)
                ? nil
                : L10n.t("url должен быть абсолютным http(s) адресом", "url must be an absolute http(s) URL")
        case .browserSearch:
            return parameter(ActionParameters.query) == nil ? missing(ActionParameters.query) : nil
        case .openApp:
            return parameter(ActionParameters.appName) == nil ? missing(ActionParameters.appName) : nil
        case .runShortcut:
            return parameter(ActionParameters.shortcutName) == nil ? missing(ActionParameters.shortcutName) : nil
        case .browserClick:
            if parameter(ActionParameters.text) != nil
                || parameter(ActionParameters.selector) != nil
                || parameter(ActionParameters.elementID) != nil {
                return nil
            }
            return L10n.t(
                "нужен один из параметров: text, selector или element_id",
                "one of text, selector or element_id is required"
            )
        case .browserFill:
            if parameter(ActionParameters.fieldLabel) == nil
                && parameter(ActionParameters.selector) == nil
                && parameter(ActionParameters.elementID) == nil {
                return L10n.t(
                    "нужен один из параметров: field, selector или element_id",
                    "one of field, selector or element_id is required"
                )
            }
            return parameter(ActionParameters.value) == nil ? missing(ActionParameters.value) : nil
        case .browserScroll:
            let direction = parameter(ActionParameters.direction) ?? "down"
            return ["up", "down", "top", "bottom"].contains(direction)
                ? nil
                : L10n.t("direction должен быть up, down, top или bottom", "direction must be up, down, top or bottom")
        case .writeFile:
            if parameter(ActionParameters.path) == nil { return missing(ActionParameters.path) }
            return parameter(ActionParameters.content) == nil ? missing(ActionParameters.content) : nil
        case .askUser:
            return parameter(ActionParameters.message) == nil ? missing(ActionParameters.message) : nil
        case .externalLaunchApp:
            if parameter(ActionParameters.bundleID) != nil || parameter(ActionParameters.appName) != nil { return nil }
            return L10n.t("нужен параметр «bundle_id» или «app»", "bundle_id or app is required")
        case .externalTap:
            if parameter(ActionParameters.elementLabel) != nil
                || parameter(ActionParameters.text) != nil
                || parameter(ActionParameters.elementID) != nil {
                return nil
            }
            return missing(ActionParameters.elementLabel)
        case .externalType:
            return parameter(ActionParameters.text) == nil ? missing(ActionParameters.text) : nil
        case .browserExtract, .browserBack, .speak, .copyToClipboard, .externalSwipe, .observe, .finish:
            return nil
        }
    }
}

public enum ActionStatus: String, Codable, Sendable {
    case succeeded
    case failed
    case cancelled
    case blocked
    case needsConfirmation
}

public struct ActionResult: Codable, Sendable {
    public var status: ActionStatus
    public var output: String
    public var errorMessage: String?
    public var durationMilliseconds: Int
    public var observation: Observation?
    public var performedBy: String

    public init(
        status: ActionStatus,
        output: String = "",
        errorMessage: String? = nil,
        durationMilliseconds: Int = 0,
        observation: Observation? = nil,
        performedBy: String = "unknown"
    ) {
        self.status = status
        self.output = output
        self.errorMessage = errorMessage
        self.durationMilliseconds = durationMilliseconds
        self.observation = observation
        self.performedBy = performedBy
    }

    public var succeeded: Bool { status == .succeeded }
}

public enum URLValidator {
    public static func isWebURL(_ string: String) -> Bool {
        guard let url = URL(string: string), let scheme = url.scheme?.lowercased() else { return false }
        return (scheme == "http" || scheme == "https") && url.host != nil
    }

    public static func scheme(of string: String) -> String? {
        URL(string: string)?.scheme?.lowercased()
    }
}
