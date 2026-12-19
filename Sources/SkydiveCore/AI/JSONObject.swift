import Foundation

/// Tolerant read-only wrapper over `JSONSerialization` output. Language models routinely return
/// numbers where strings are expected or omit optional keys, so decoding is done defensively here
/// instead of failing the whole turn with a `DecodingError`.
public struct JSONObject {
    public let raw: [String: Any]

    public init?(_ any: Any?) {
        guard let dictionary = any as? [String: Any] else { return nil }
        self.raw = dictionary
    }

    public subscript(key: String) -> Any? { raw[key] }

    public func string(_ key: String) -> String? {
        guard let value = raw[key] else { return nil }
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    public func bool(_ key: String) -> Bool? {
        guard let value = raw[key] else { return nil }
        if let bool = value as? Bool { return bool }
        if let number = value as? NSNumber { return number.boolValue }
        if let string = value as? String {
            switch string.lowercased() {
            case "true", "yes", "1": return true
            case "false", "no", "0": return false
            default: return nil
            }
        }
        return nil
    }

    public func int(_ key: String) -> Int? {
        guard let value = raw[key] else { return nil }
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) }
        return nil
    }

    public func object(_ key: String) -> JSONObject? {
        JSONObject(raw[key])
    }

    public func array(_ key: String) -> [Any]? {
        raw[key] as? [Any]
    }

    /// Accepts `{"a": "b"}`, `{"a": 1}`, `{"a": true}` and `{"a": ["x","y"]}` by stringifying
    /// scalars, because models rarely keep parameter values strictly string-typed.
    public func stringMap(_ key: String) -> [String: String] {
        guard let dictionary = raw[key] as? [String: Any] else { return [:] }
        var result: [String: String] = [:]
        for (k, v) in dictionary {
            if let string = Self.scalarString(v) {
                result[k] = string
            }
        }
        return result
    }

    /// Flattens a JSON scalar into the string form an action parameter can carry.
    public static func scalarString(_ value: Any?) -> String? {
        guard let value, !(value is NSNull) else { return nil }
        if let string = value as? String {
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : string
        }
        if let bool = value as? Bool { return bool ? "true" : "false" }
        if let number = value as? NSNumber { return number.stringValue }
        if let array = value as? [Any] {
            let parts = array.compactMap { scalarString($0) }
            return parts.isEmpty ? nil : parts.joined(separator: ", ")
        }
        if let dictionary = value as? [String: Any] {
            if let label = dictionary["label"] as? String { return label }
            if let identifier = dictionary["id"] as? String { return identifier }
            if let name = dictionary["name"] as? String { return name }
            if let text = dictionary["text"] as? String { return text }
        }
        return nil
    }
}

public enum ModelOutputParser {
    /// Pulls the first balanced JSON object out of model output, tolerating prose, code fences and
    /// trailing commas.
    public static func extractJSONObject(from text: String) -> [String: Any]? {
        // Whichever delimiter appears first wins: models sometimes answer with a bare array.
        let firstObject = text.firstIndex(of: "{")
        let firstArray = text.firstIndex(of: "[")
        if let arrayStart = firstArray, firstObject == nil || arrayStart < firstObject! {
            if let array = extractBalanced(from: text, open: "[", close: "]"),
               let parsed = try? JSONSerialization.jsonObject(with: Data(repair(array).utf8)) as? [Any] {
                return ["steps": parsed]
            }
        }
        if let direct = extractBalanced(from: text, open: "{", close: "}") {
            if let object = try? JSONSerialization.jsonObject(with: Data(direct.utf8)) as? [String: Any] {
                return object
            }
            let repaired = repair(direct)
            if let object = try? JSONSerialization.jsonObject(with: Data(repaired.utf8)) as? [String: Any] {
                return object
            }
        }
        // Some models answer with a bare array; wrap it so callers see a uniform shape.
        if let array = extractBalanced(from: text, open: "[", close: "]"),
           let parsed = try? JSONSerialization.jsonObject(with: Data(repair(array).utf8)) as? [Any] {
            return ["steps": parsed]
        }
        return nil
    }

    static func extractBalanced(from text: String, open: Character, close: Character) -> String? {
        guard let start = text.firstIndex(of: open) else { return nil }
        var depth = 0
        var inString = false
        var escaped = false
        var index = start
        while index < text.endIndex {
            let character = text[index]
            if inString {
                if escaped {
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else if character == "\"" {
                    inString = false
                }
            } else {
                if character == "\"" {
                    inString = true
                } else if character == open {
                    depth += 1
                } else if character == close {
                    depth -= 1
                    if depth == 0 {
                        return String(text[start...index])
                    }
                }
            }
            index = text.index(after: index)
        }
        return nil
    }

    static func repair(_ json: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: ",\\s*([}\\]])") else { return json }
        let range = NSRange(json.startIndex..., in: json)
        return regex.stringByReplacingMatches(in: json, range: range, withTemplate: "$1")
    }
}
