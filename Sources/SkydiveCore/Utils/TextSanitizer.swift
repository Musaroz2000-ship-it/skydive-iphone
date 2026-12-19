import Foundation

/// Removes credential-shaped strings before anything is written to logs, memory or a model request.
public enum TextSanitizer {
    private static let patterns: [(String, String)] = [
        (#"\bsk-[A-Za-z0-9_\-]{12,}\b"#, "<redacted-key>"),
        (#"\bnvapi-[A-Za-z0-9_\-]{12,}\b"#, "<redacted-key>"),
        (#"\bsk-or-v1-[A-Za-z0-9]{12,}\b"#, "<redacted-key>"),
        (#"\bBearer\s+[A-Za-z0-9._\-]{12,}"#, "Bearer <redacted>"),
        (#"\b(?:\d[ -]?){13,19}\b"#, "<redacted-card>"),
        (#"\b[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}\b"#, "<redacted-email>")
    ]

    public static func sanitize(_ text: String) -> String {
        var result = text
        for (pattern, replacement) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: replacement)
        }
        return result
    }

    /// Trims model/log text to a sane size so a runaway page cannot blow up the context window.
    public static func truncate(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        let end = text.index(text.startIndex, offsetBy: limit)
        return String(text[text.startIndex..<end]) + "\n…[truncated]"
    }
}
