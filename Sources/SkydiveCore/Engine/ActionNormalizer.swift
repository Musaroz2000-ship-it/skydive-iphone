import Foundation

/// Brings model output into the canonical shape the validator and the executor expect. It only
/// renames and repairs values — it never adds capabilities and never relaxes `SecurityPolicy`,
/// which still runs on the normalized action afterwards.
public enum ActionNormalizer {
    public static func normalize(_ action: ActionRequest, elements: [ScreenElement] = []) -> ActionRequest {
        var copy = action
        copy.parameters = canonicalParameters(for: action.kind, raw: action.parameters, elements: elements)
        return copy
    }

    public static func canonicalParameters(
        for kind: ActionKind,
        raw: [String: String],
        elements: [ScreenElement] = []
    ) -> [String: String] {
        var result: [String: String] = [:]
        let specs = ActionSchema.parameters(for: kind)

        for spec in specs {
            if let value = clean(raw[spec.name]) {
                result[spec.name] = value
            }
        }
        for spec in specs where result[spec.name] == nil {
            for alias in spec.aliases {
                if let value = clean(raw[alias]) {
                    result[spec.name] = value
                    break
                }
            }
        }
        for (key, value) in raw where result[key] == nil {
            if let value = clean(value) {
                result[key] = value
            }
        }

        switch kind {
        case .openURL, .browserOpen:
            if let url = result[ActionParameters.url] {
                result[ActionParameters.url] = repairURL(url)
            }
        case .browserScroll:
            result[ActionParameters.direction] = normalizeDirection(result[ActionParameters.direction] ?? "down")
        case .externalSwipe:
            result[ActionParameters.direction] = normalizeDirection(result[ActionParameters.direction] ?? "up")
        case .browserClick:
            resolveElementID(in: &result, elements: elements, labelKey: ActionParameters.text)
            if result[ActionParameters.text] == nil, let selector = result[ActionParameters.selector] {
                result[ActionParameters.selector] = selector.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        case .browserFill:
            if let field = result[ActionParameters.fieldLabel], looksLikeSelector(field), result[ActionParameters.selector] == nil {
                result[ActionParameters.selector] = field
            }
            resolveElementID(in: &result, elements: elements, labelKey: ActionParameters.fieldLabel)
        case .externalTap:
            resolveElementID(in: &result, elements: elements, labelKey: ActionParameters.elementLabel)
        default:
            break
        }
        return result
    }

    private static func clean(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    /// `"example.com"` and `"www.example.com/page"` are what models emit when they skip the scheme.
    static func repairURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }
        if URLValidator.isWebURL(trimmed) { return trimmed }
        let lowered = trimmed.lowercased()
        if lowered.hasPrefix("http://") || lowered.hasPrefix("https://") { return trimmed }
        if trimmed.contains(" "), !trimmed.contains("://") { return trimmed }
        if trimmed.contains(".") && !trimmed.contains("://") {
            return "https://" + trimmed
        }
        return trimmed
    }

    static func normalizeDirection(_ raw: String) -> String {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "up", "вверх", "выше", "scroll_up", "scrollup": return "up"
        case "top", "начало", "в начало", "start": return "top"
        case "bottom", "конец", "в конец", "end": return "bottom"
        default: return "down"
        }
    }

    static func looksLikeSelector(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.hasPrefix("#") || trimmed.hasPrefix(".") || trimmed.hasPrefix("[") || trimmed.hasPrefix("input") || trimmed.hasPrefix("textarea") {
            return true
        }
        return trimmed.contains(" > ") || trimmed.contains("[name=") || trimmed.contains("[type=")
    }

    /// The observation prints elements as `id=… role=… label="…"`, so models often answer with the
    /// id alone. Resolving it to the visible label keeps the DOM script (which matches on labels)
    /// working without teaching it about ids.
    private static func resolveElementID(in parameters: inout [String: String], elements: [ScreenElement], labelKey: String) {
        guard let identifier = parameters[ActionParameters.elementID], !elements.isEmpty else { return }
        guard let element = elements.first(where: { $0.id == identifier }) else { return }
        if parameters[labelKey] == nil, !element.label.isEmpty {
            parameters[labelKey] = element.label
        }
    }
}
