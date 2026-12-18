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
        case .inAppBrowser: return "In-app browser"
        case .webSearch: return "Web search"
        case .deepLinks: return "Deep links & URL schemes"
        case .shortcuts: return "Shortcuts"
        case .appIntents: return "App Intents"
        case .screenCapture: return "Screen capture"
        case .ocr: return "OCR / Vision"
        case .speechInput: return "Voice input"
        case .speechOutput: return "Voice output"
        case .fileSystem: return "Files"
        case .clipboard: return "Clipboard"
        case .externalNode: return "External Mac node"
        case .backgroundAutomation: return "Background automation"
        case .systemAutomation: return "System-wide automation"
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
        case .available: return "Available"
        case .needsPermission: return "Needs permission"
        case .unavailable: return "Unavailable"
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
