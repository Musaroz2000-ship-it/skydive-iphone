import Foundation

public struct NormalizedRect: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var centerX: Double { x + width / 2 }
    public var centerY: Double { y + height / 2 }
    public var area: Double { max(0, width) * max(0, height) }
}

public enum ElementRole: String, Codable, Sendable {
    case button
    case link
    case textField
    case searchField
    case tab
    case heading
    case text
    case image
    case unknown
}

public enum ElementSource: String, Codable, Sendable {
    case screenOCR
    case browserDOM
    case accessibility
    case externalNode
}

public struct ScreenElement: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var label: String
    public var role: ElementRole
    public var frame: NormalizedRect
    public var confidence: Double
    public var source: ElementSource
    public var isSecure: Bool

    public init(
        id: String,
        label: String,
        role: ElementRole,
        frame: NormalizedRect,
        confidence: Double,
        source: ElementSource,
        isSecure: Bool = false
    ) {
        self.id = id
        self.label = label
        self.role = role
        self.frame = frame
        self.confidence = confidence
        self.source = source
        self.isSecure = isSecure
    }

    public static func make(
        label: String,
        role: ElementRole,
        frame: NormalizedRect,
        confidence: Double = 1.0,
        source: ElementSource
    ) -> ScreenElement {
        ScreenElement(
            id: StableHash.elementID(label: label, x: frame.x, y: frame.y),
            label: label,
            role: role,
            frame: frame,
            confidence: confidence,
            source: source,
            isSecure: SecureContentDetector.isSensitive(label: label)
        )
    }
}

/// Heuristics that keep password / payment / one-time-code text out of model prompts and memory.
public enum SecureContentDetector {
    private static let keywords = [
        "password", "passcode", "пароль", "one-time", "one time", "otp", "verification code",
        "cvv", "cvc", "card number", "security code", "secret", "api key", "seed phrase"
    ]

    public static func isSensitive(label: String) -> Bool {
        let lowered = label.lowercased()
        return keywords.contains { lowered.contains($0) }
    }

    public static func redact(_ text: String) -> String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var result: [String] = []
        var pendingValue = false
        for line in lines {
            if isSensitive(label: line) {
                result.append("[redacted sensitive line]")
                pendingValue = isBareLabel(line)
                continue
            }
            if pendingValue {
                pendingValue = false
                if !line.trimmingCharacters(in: .whitespaces).isEmpty {
                    result.append("[redacted sensitive value]")
                    continue
                }
            }
            result.append(line)
        }
        return result.joined(separator: "\n")
    }

    /// OCR puts a field label and its value on separate lines, so a bare label ("Password")
    /// means the following line is the secret that has to disappear as well.
    private static func isBareLabel(_ line: String) -> Bool {
        var remainder = line.lowercased()
        for keyword in keywords {
            remainder = remainder.replacingOccurrences(of: keyword, with: "")
        }
        let stripped = remainder.trimmingCharacters(in: CharacterSet(charactersIn: " :：-–—*•.\t"))
        return stripped.isEmpty
    }
}

public enum ObservationSource: String, Codable, Sendable {
    case screenCapture
    case inAppBrowser
    case externalNode
    case none
}

public struct Observation: Codable, Sendable {
    public var source: ObservationSource
    public var timestamp: Date
    public var summary: String
    public var elements: [ScreenElement]
    public var text: String
    public var context: String
    public var imageBase64JPEG: String?
    public var imageWidth: Int?
    public var imageHeight: Int?

    public init(
        source: ObservationSource,
        timestamp: Date = Date(),
        summary: String = "",
        elements: [ScreenElement] = [],
        text: String = "",
        context: String = "",
        imageBase64JPEG: String? = nil,
        imageWidth: Int? = nil,
        imageHeight: Int? = nil
    ) {
        self.source = source
        self.timestamp = timestamp
        self.summary = summary
        self.elements = elements
        self.text = text
        self.context = context
        self.imageBase64JPEG = imageBase64JPEG
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
    }

    public static var empty: Observation { Observation(source: .none, summary: L10n.t("Наблюдение недоступно", "No observation available")) }

    /// Compact, token-efficient description of what the agent can currently see and touch.
    public func promptDescription(maxElements: Int = 80, maxTextCharacters: Int = 4000) -> String {
        var lines: [String] = []
        lines.append("source: \(source.rawValue)")
        if !context.isEmpty { lines.append("context: \(TextSanitizer.truncate(context, limit: 400))") }
        if !summary.isEmpty { lines.append("summary: \(TextSanitizer.truncate(summary, limit: 600))") }

        let visible = elements
            .filter { !$0.isSecure }
            .prefix(maxElements)
        if !visible.isEmpty {
            lines.append("elements:")
            for element in visible {
                let position = String(format: "x=%.2f y=%.2f w=%.2f h=%.2f", element.frame.x, element.frame.y, element.frame.width, element.frame.height)
                lines.append("- id=\(element.id) role=\(element.role.rawValue) label=\"\(TextSanitizer.truncate(element.label, limit: 120))\" \(position)")
            }
        }
        let visibleText = SecureContentDetector.redact(text)
        if !visibleText.isEmpty {
            lines.append("text:")
            lines.append(TextSanitizer.truncate(visibleText, limit: maxTextCharacters))
        }
        return lines.joined(separator: "\n")
    }

    public var hasVisualPayload: Bool { imageBase64JPEG != nil }
}

public struct ScreenDiff: Codable, Sendable {
    public var appeared: [ScreenElement]
    public var disappeared: [ScreenElement]
    public var unchangedCount: Int

    public init(appeared: [ScreenElement] = [], disappeared: [ScreenElement] = [], unchangedCount: Int = 0) {
        self.appeared = appeared
        self.disappeared = disappeared
        self.unchangedCount = unchangedCount
    }

    public var isEmpty: Bool { appeared.isEmpty && disappeared.isEmpty }

    public var summary: String {
        if isEmpty { return "screen unchanged" }
        let added = appeared.prefix(5).map(\.label).joined(separator: ", ")
        let removed = disappeared.prefix(5).map(\.label).joined(separator: ", ")
        var parts: [String] = []
        if !appeared.isEmpty { parts.append("appeared: \(added)") }
        if !disappeared.isEmpty { parts.append("disappeared: \(removed)") }
        return parts.joined(separator: "; ")
    }
}
