import Foundation

public enum CapabilityID: String, Codable, CaseIterable, Identifiable, Sendable {
    case inAppBrowser
    case webSearch
    case deepLinks
    case shortcuts
    case appIntents
    case screenCapture
    case ocr
    case speechInput
    case speechOutput
    case fileSystem
    case clipboard
    case externalNode
    case backgroundAutomation
    case systemAutomation

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .inAppBrowser: return L10n.t("Встроенный браузер", "In-app browser")
        case .webSearch: return L10n.t("Веб-поиск", "Web search")
        case .deepLinks: return L10n.t("Deep links и URL-схемы", "Deep links & URL schemes")
        case .shortcuts: return L10n.t("Ярлыки Shortcuts", "Shortcuts")
        case .appIntents: return L10n.t("App Intents", "App Intents")
        case .screenCapture: return L10n.t("Запись экрана", "Screen capture")
        case .ocr: return L10n.t("OCR / Vision", "OCR / Vision")
        case .speechInput: return L10n.t("Голосовой ввод", "Voice input")
        case .speechOutput: return L10n.t("Голосовой вывод", "Voice output")
        case .fileSystem: return L10n.t("Файлы", "Files")
        case .clipboard: return L10n.t("Буфер обмена", "Clipboard")
        case .externalNode: return L10n.t("Внешний Mac-узел", "External Mac node")
        case .backgroundAutomation: return L10n.t("Фоновые задачи", "Background automation")
        case .systemAutomation: return L10n.t("Системная автоматизация", "System-wide automation")
        }
    }
}

public enum CapabilityAvailability: Sendable, Equatable {
    case available
    case needsPermission(String)
    case unavailable(String)

    public var isUsable: Bool {
        if case .available = self { return true }
        return false
    }

    public var label: String {
        switch self {
        case .available: return L10n.t("Доступно", "Available")
        case .needsPermission: return L10n.t("Нужно разрешение", "Needs permission")
        case .unavailable: return L10n.t("Недоступно", "Unavailable")
        }
    }

    public var detail: String {
        switch self {
        case .available: return "Ready to use"
        case .needsPermission(let reason): return reason
        case .unavailable(let reason): return reason
        }
    }
}

public struct CapabilityDescriptor: Identifiable, Sendable {
    public var id: CapabilityID
    public var availability: CapabilityAvailability
    public var actions: [ActionKind]
    public var limitation: String

    public init(id: CapabilityID, availability: CapabilityAvailability, actions: [ActionKind], limitation: String) {
        self.id = id
        self.availability = availability
        self.actions = actions
        self.limitation = limitation
    }

    public var displayName: String { id.displayName }
}

public enum ActionDecisionSource: String, Codable, Sendable {
    case model
    case policy
    case fallback
}
