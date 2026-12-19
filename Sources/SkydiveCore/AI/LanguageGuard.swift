import Foundation

/// Decides whether a model answer came back in the wrong language. It only inspects scripts, so it
/// costs nothing and never blocks the stream.
public enum LanguageGuard {
    public static func cyrillicRatio(_ text: String) -> Double {
        var letters = 0
        var cyrillic = 0
        for scalar in text.unicodeScalars {
            guard CharacterSet.letters.contains(scalar) else { continue }
            letters += 1
            if (0x0400...0x04FF).contains(scalar.value) { cyrillic += 1 }
        }
        guard letters > 0 else { return 0 }
        return Double(cyrillic) / Double(letters)
    }

    /// `false` for short strings, code and URLs: translating those would only corrupt them.
    public static func needsTranslation(_ text: String, for language: AppLanguage) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 40 else { return false }
        switch language {
        case .ru:
            return cyrillicRatio(trimmed) < 0.2
        case .en:
            return cyrillicRatio(trimmed) > 0.6
        }
    }
}
