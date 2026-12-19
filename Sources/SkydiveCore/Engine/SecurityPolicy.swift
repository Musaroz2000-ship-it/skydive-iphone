import Foundation

public enum ActionRisk: String, Codable, Sendable {
    case low
    case medium
    case high
}

public enum PolicyDecision: Sendable, Equatable {
    case allow
    case requireConfirmation(String)
    case deny(String)
}

/// Central gate in front of every side effect. It is intentionally conservative: anything that
/// leaves the app, types into a form, or could spend money / publish content needs the user.
public struct SecurityPolicy: Sendable {
    public var allowExternalNode: Bool
    public var autoApproveLowRisk: Bool

    public init(allowExternalNode: Bool = false, autoApproveLowRisk: Bool = true) {
        self.allowExternalNode = allowExternalNode
        self.autoApproveLowRisk = autoApproveLowRisk
    }

    private static let destructiveKeywords = [
        "delete", "remove", "buy", "purchase", "pay", "checkout", "order", "subscribe",
        "publish", "post", "send", "submit", "transfer", "confirm", "unsubscribe", "cancel plan",
        "удалить", "купить", "оплатить", "отправить", "опубликовать", "подтвердить", "заказать"
    ]

    private static let sensitiveFieldKeywords = [
        "password", "passcode", "пароль", "card", "cvv", "cvc", "iban", "ssn", "security code",
        "one-time", "otp", "verification code"
    ]

    public func risk(of action: ActionRequest) -> ActionRisk {
        switch action.kind {
        case .observe, .speak, .copyToClipboard, .finish:
            return .low
        case .askUser:
            return .low
        case .browserOpen, .browserSearch, .browserExtract, .browserScroll, .browserBack:
            return .low
        case .writeFile:
            return .low
        case .browserClick:
            let label = action.parameter(ActionParameters.text)
                ?? action.parameter(ActionParameters.selector)
                ?? action.parameter(ActionParameters.elementID)
                ?? ""
            return containsKeyword(label, in: Self.destructiveKeywords) ? .high : .low
        case .browserFill:
            return .low
        case .openURL:
            return .low
        case .runShortcut:
            return .high
        case .openApp:
            return .medium
        case .externalLaunchApp, .externalTap, .externalType, .externalSwipe:
            return .high
        }
    }

    public func evaluate(_ action: ActionRequest, goal: String = "") -> PolicyDecision {
        if let validation = action.validationError() {
            return .deny(L10n.t("некорректное действие: \(validation)", "invalid action: \(validation)"))
        }
        switch action.kind {
        case .writeFile:
            if let path = action.parameter(ActionParameters.path) {
                if path.contains("..") || path.hasPrefix("/") || path.lowercased().contains("keychain") {
                    return .deny(L10n.t("путь файла должен оставаться внутри песочницы приложения: \(path)", "file path must stay inside the app sandbox: \(path)"))
                }
            }
        case .browserFill:
            let field = (action.parameter(ActionParameters.fieldLabel) ?? "").lowercased()
            if Self.sensitiveFieldKeywords.contains(where: { field.contains($0) }) {
                return .deny(L10n.t("не ввожу текст в поле пароля или платежа", "refusing to type into a password or payment field"))
            }
            if containsKeyword(goal, in: Self.destructiveKeywords) {
                return .requireConfirmation(L10n.t("в задаче упоминаются покупка, удаление, публикация или отправка — подтвердите продолжение", "the task mentions a purchase, deletion, publication or message; confirm before continuing"))
            }
        case .openApp:
            if let scheme = action.parameter(ActionParameters.scheme), !Self.allowedSchemes.contains(scheme.lowercased()) {
                return .deny(L10n.t("схема «\(scheme)» не разрешена", "scheme “\(scheme)” is not in the allow-list"))
            }
        case .externalLaunchApp, .externalTap, .externalType, .externalSwipe:
            guard allowExternalNode else {
                return .deny(L10n.t("внешний Mac-узел отключён в настройках", "the external Mac node is disabled in Settings"))
            }
        case .browserClick, .openURL:
            if containsKeyword(goal, in: Self.destructiveKeywords) {
                return .requireConfirmation(L10n.t("в задаче упоминаются покупка, удаление, публикация или отправка — подтвердите продолжение", "the task mentions a purchase, deletion, publication or message; confirm before continuing"))
            }
        default:
            break
        }

        let risk = risk(of: action)
        if action.requiresConfirmation || risk == .high {
            return .requireConfirmation(L10n.t("«\(action.kind.displayName)» может изменить данные вне приложения", "\(action.kind.displayName) can change things outside the app"))
        }
        if risk == .medium && !autoApproveLowRisk {
            return .requireConfirmation(L10n.t("«\(action.kind.displayName)» требует вашего подтверждения", "\(action.kind.displayName) needs your approval"))
        }
        if risk == .medium {
            return .requireConfirmation("\(action.kind.displayName): \(action.summary)")
        }
        return .allow
    }

    static let allowedSchemes: Set<String> = [
        "http", "https", "shortcuts", "safari", "maps", "mailto", "tel", "sms", "files",
        "googlechrome", "firefox", "brave", "yandexbrowser", "yandexmaps", "tg", "whatsapp"
    ]

    private func containsKeyword(_ text: String, in keywords: [String]) -> Bool {
        let lowered = text.lowercased()
        return keywords.contains { lowered.contains($0) }
    }
}

public protocol Confirming: Sendable {
    func confirm(_ request: ConfirmationRequest) async -> Bool
}

public struct AutoApproveConfirmer: Confirming {
    public init() {}
    public func confirm(_ request: ConfirmationRequest) async -> Bool { true }
}

public struct DenyAllConfirmer: Confirming {
    public init() {}
    public func confirm(_ request: ConfirmationRequest) async -> Bool { false }
}


/// Bridges the UI into the engine without leaking MainActor types into SkydiveCore.
public struct ClosureConfirmer: Confirming {
    private let handler: @Sendable (ConfirmationRequest) async -> Bool

    public init(handler: @escaping @Sendable (ConfirmationRequest) async -> Bool) {
        self.handler = handler
    }

    public func confirm(_ request: ConfirmationRequest) async -> Bool {
        await handler(request)
    }
}
