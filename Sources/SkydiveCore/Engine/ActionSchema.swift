import Foundation

/// One accepted parameter of an action: the canonical key, the aliases models actually emit, and
/// whether the executor needs it.
public struct ActionParameterSpec: Sendable, Equatable {
    public var name: String
    public var aliases: [String]
    public var required: Bool
    public var hint: String

    public init(name: String, aliases: [String] = [], required: Bool = false, hint: String = "") {
        self.name = name
        self.aliases = aliases
        self.required = required
        self.hint = hint
    }
}

/// Single source of truth for the action contract. The prompt, the validator and the normalizer all
/// read from here, so they cannot drift apart the way they did when the model was told only action
/// names and then invented its own parameter keys.
public enum ActionSchema {
    public static func parameters(for kind: ActionKind) -> [ActionParameterSpec] {
        switch kind {
        case .browserOpen, .openURL:
            return [
                ActionParameterSpec(name: ActionParameters.url, aliases: ["link", "href", "address", "page", "target", "uri"], required: true, hint: "абсолютный http(s) URL")
            ]
        case .browserSearch:
            return [
                ActionParameterSpec(name: ActionParameters.query, aliases: ["q", "text", "search", "search_query", "term", "keywords"], required: true, hint: "поисковый запрос")
            ]
        case .browserClick:
            return [
                ActionParameterSpec(name: ActionParameters.text, aliases: ["label", "element_label", "element", "target", "name", "title", "value", "button"], hint: "видимая подпись элемента"),
                ActionParameterSpec(name: ActionParameters.selector, aliases: ["css", "css_selector", "cssSelector"], hint: "CSS-селектор"),
                ActionParameterSpec(name: ActionParameters.elementID, aliases: ["id", "elementId", "element_id", "target_id"], hint: "id элемента из observation")
            ]
        case .browserFill:
            return [
                ActionParameterSpec(name: ActionParameters.fieldLabel, aliases: ["field", "field_label", "label", "element_label", "name", "title"], required: true, hint: "подпись или name поля"),
                ActionParameterSpec(name: ActionParameters.value, aliases: ["text", "input", "content", "data", "typed_text", "query"], required: true, hint: "что ввести"),
                ActionParameterSpec(name: ActionParameters.selector, aliases: ["css", "css_selector"], hint: "CSS-селектор поля"),
                ActionParameterSpec(name: ActionParameters.elementID, aliases: ["id", "elementId", "target_id"], hint: "id элемента из observation")
            ]
        case .browserScroll:
            return [
                ActionParameterSpec(name: ActionParameters.direction, aliases: ["dir", "to", "scroll"], hint: "up, down, top или bottom")
            ]
        case .browserExtract, .browserBack, .observe:
            return []
        case .openApp:
            return [
                ActionParameterSpec(name: ActionParameters.appName, aliases: ["app", "app_name", "application", "name"], required: true, hint: "название приложения"),
                ActionParameterSpec(name: ActionParameters.scheme, aliases: ["url_scheme", "deeplink"], hint: "URL-схема, если известна")
            ]
        case .runShortcut:
            return [
                ActionParameterSpec(name: ActionParameters.shortcutName, aliases: ["name", "shortcut", "shortcut_name", "title"], required: true, hint: "имя ярлыка в Shortcuts")
            ]
        case .speak:
            return [
                ActionParameterSpec(name: ActionParameters.message, aliases: ["text", "answer", "speech"], hint: "что произнести")
            ]
        case .writeFile:
            return [
                ActionParameterSpec(name: ActionParameters.path, aliases: ["file", "filename", "file_path", "name"], required: true, hint: "имя файла внутри Documents"),
                ActionParameterSpec(name: ActionParameters.content, aliases: ["text", "body", "data", "content"], required: true, hint: "содержимое файла")
            ]
        case .copyToClipboard:
            return [
                ActionParameterSpec(name: ActionParameters.content, aliases: ["text", "value"], hint: "что скопировать")
            ]
        case .askUser:
            return [
                ActionParameterSpec(name: ActionParameters.message, aliases: ["text", "question"], required: true, hint: "вопрос пользователю")
            ]
        case .externalLaunchApp:
            return [
                ActionParameterSpec(name: ActionParameters.bundleID, aliases: ["bundle", "app_id", "bundleId"], hint: "bundle id приложения на Mac"),
                ActionParameterSpec(name: ActionParameters.appName, aliases: ["app", "app_name", "name"], hint: "название приложения")
            ]
        case .externalTap:
            return [
                ActionParameterSpec(name: ActionParameters.elementLabel, aliases: ["label", "text", "element"], hint: "подпись элемента"),
                ActionParameterSpec(name: ActionParameters.elementID, aliases: ["id", "elementId"], hint: "id элемента из observation")
            ]
        case .externalType:
            return [
                ActionParameterSpec(name: ActionParameters.text, aliases: ["value", "content", "input"], required: true, hint: "текст для ввода")
            ]
        case .externalSwipe:
            return [
                ActionParameterSpec(name: ActionParameters.direction, aliases: ["dir", "to"], hint: "up, down, left или right")
            ]
        case .finish:
            return [
                ActionParameterSpec(name: ActionParameters.message, aliases: ["answer", "text", "summary"], hint: "итог для пользователя")
            ]
        }
    }

    /// Rendered into the decision prompt. Keeping this next to `parameters(for:)` is what keeps the
    /// contract, the validator and the executor in sync.
    public static func promptContract(for kinds: [ActionKind]) -> String {
        var lines: [String] = [L10n.t(
            "Параметры действий. Ключи в \"parameters\" — только эти (алиасы допустимы, но канонический ключ надёжнее):",
            "Action parameters. Use only these keys inside \"parameters\" (aliases work, canonical keys are safer):"
        )]
        for kind in kinds {
            let specs = parameters(for: kind)
            guard !specs.isEmpty else {
                lines.append("- \(kind.rawValue): \(L10n.t("без параметров", "no parameters"))")
                continue
            }
            let rendered = specs.map { spec -> String in
                let flags = spec.required
                    ? L10n.t("обязателен", "required")
                    : L10n.t("опционально", "optional")
                let hint = spec.hint.isEmpty ? "" : " — \(spec.hint)"
                return "\(spec.name) (\(flags))\(hint)"
            }
            lines.append("- \(kind.rawValue): " + rendered.joined(separator: "; "))
        }
        lines.append(L10n.t(
            "Для browserClick нужно хотя бы одно из: text, selector, element_id. Для browserFill нужны field и value (selector/element_id могут заменить field).",
            "browserClick needs at least one of text, selector, element_id. browserFill needs field and value (selector/element_id can replace field)."
        ))
        return lines.joined(separator: "\n")
    }
}

public extension ActionKind {
    /// Models write action names in several shapes (`browser_click`, `BrowserClick`, `click`).
    /// Resolving them here is cheaper and safer than failing the whole turn.
    static func resolve(_ raw: String) -> ActionKind? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: " ", with: "")
            .lowercased()
        if let exact = ActionKind(rawValue: raw) { return exact }
        if let match = ActionKind.allCases.first(where: {
            $0.rawValue.replacingOccurrences(of: "_", with: "").lowercased() == cleaned
        }) {
            return match
        }
        switch cleaned {
        case "open", "navigate", "goto", "visit", "browse", "openpage", "openbrowser": return .browserOpen
        case "search", "websearch", "googlesearch", "find": return .browserSearch
        case "click", "tap", "press", "submit": return .browserClick
        case "type", "fill", "input", "enter", "settext", "fillfield": return .browserFill
        case "extract", "read", "gettext", "readpage", "content": return .browserExtract
        case "scroll", "scrolldown", "scrollup": return .browserScroll
        case "back", "goback", "previous": return .browserBack
        case "done", "finish", "complete", "end": return .finish
        case "say", "speak", "tts": return .speak
        case "ask", "askuser", "question": return .askUser
        case "write", "writefile", "savefile", "save": return .writeFile
        case "copy", "clipboard", "copytoclipboard": return .copyToClipboard
        case "observe", "screenshot", "look": return .observe
        default: return nil
        }
    }
}
