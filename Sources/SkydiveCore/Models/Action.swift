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
        case .openURL: return "Open link"
        case .openApp: return "Open app"
        case .runShortcut: return "Run shortcut"
        case .browserOpen: return "Open page"
        case .browserSearch: return "Search web"
        case .browserExtract: return "Extract page"
        case .browserClick: return "Click element"
        case .browserFill: return "Fill field"
        case .browserScroll: return "Scroll page"
        case .browserBack: return "Go back"
        case .speak: return "Speak"
        case .writeFile: return "Write file"
        case .copyToClipboard: return "Copy to clipboard"
        case .askUser: return "Ask user"
        case .externalLaunchApp: return "Launch app (Mac node)"
        case .externalTap: return "Tap (Mac node)"
        case .externalType: return "Type (Mac node)"
        case .externalSwipe: return "Swipe (Mac node)"
        case .observe: return "Observe screen"
        case .finish: return "Finish"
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
        case .openURL, .browserOpen: return "Open \(parameter(ActionParameters.url) ?? "link")"
        case .browserSearch: return "Search “\(parameter(ActionParameters.query) ?? "")”"
        case .openApp: return "Open app \(parameter(ActionParameters.appName) ?? "")"
        case .runShortcut: return "Run shortcut \(parameter(ActionParameters.shortcutName) ?? "")"
        case .browserExtract: return "Read page content"
        case .browserClick: return "Click “\(parameter(ActionParameters.text) ?? parameter(ActionParameters.selector) ?? "")”"
        case .browserFill: return "Fill “\(parameter(ActionParameters.fieldLabel) ?? "")”"
        case .browserScroll: return "Scroll \(parameter(ActionParameters.direction) ?? "down")"
        case .browserBack: return "Go back"
        case .speak: return "Speak answer"
        case .writeFile: return "Write \(parameter(ActionParameters.path) ?? "file")"
        case .copyToClipboard: return "Copy to clipboard"
        case .askUser: return parameter(ActionParameters.message) ?? "Ask user"
        case .externalLaunchApp: return "Mac node: launch \(parameter(ActionParameters.bundleID) ?? parameter(ActionParameters.appName) ?? "")"
        case .externalTap: return "Mac node: tap “\(parameter(ActionParameters.elementLabel) ?? "")”"
        case .externalType: return "Mac node: type text"
        case .externalSwipe: return "Mac node: swipe \(parameter(ActionParameters.direction) ?? "up")"
        case .observe: return "Observe screen"
        case .finish: return "Finish task"
        }
    }

    /// Returns a message when required parameters are missing or obviously malformed.
    public func validationError() -> String? {
        func require(_ key: String) -> String? {
            guard let value = parameter(key) else { return "missing parameter “\(key)”" }
            return nil
        }
        switch kind {
        case .openURL, .browserOpen:
            if let error = require(ActionParameters.url) { return error }
            guard let raw = parameter(ActionParameters.url), URLValidator.isWebURL(raw) else {
                return "url must be an absolute http(s) URL"
            }
            return nil
        case .browserSearch:
            return require(ActionParameters.query)
        case .openApp:
            return require(ActionParameters.appName)
        case .runShortcut:
            return require(ActionParameters.shortcutName)
        case .browserClick:
            if parameter(ActionParameters.text) != nil || parameter(ActionParameters.selector) != nil { return nil }
            return "missing parameter “text” or “selector”"
        case .browserFill:
            if let error = require(ActionParameters.fieldLabel) { return error }
            return require(ActionParameters.value)
        case .browserScroll:
            let direction = parameter(ActionParameters.direction) ?? "down"
            return ["up", "down", "top", "bottom"].contains(direction) ? nil : "direction must be up, down, top or bottom"
        case .writeFile:
            if let error = require(ActionParameters.path) { return error }
            return require(ActionParameters.content)
        case .askUser:
            return require(ActionParameters.message)
        case .externalLaunchApp:
            if parameter(ActionParameters.bundleID) != nil || parameter(ActionParameters.appName) != nil { return nil }
            return "missing parameter “bundle_id” or “app”"
        case .externalTap:
            if parameter(ActionParameters.elementLabel) != nil || parameter(ActionParameters.text) != nil { return nil }
            return "missing parameter “element_label”"
        case .externalType:
            return require(ActionParameters.text)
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
