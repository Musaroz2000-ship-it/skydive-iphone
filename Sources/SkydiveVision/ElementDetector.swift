#if canImport(Vision)
import Foundation
import SkydiveCore

/// Turns OCR lines into tappable/readable elements. Purely geometric and deterministic so the
/// behaviour can be tested without a real screen recording.
public enum ElementDetector {
    public static func elements(from blocks: [RecognizedTextBlock], minimumConfidence: Double = 0.25) -> [ScreenElement] {
        var elements: [ScreenElement] = []
        var seen = Set<String>()
        for block in blocks where block.confidence >= minimumConfidence {
            let text = normalize(block.text)
            guard !text.isEmpty else { continue }
            let role = role(for: text, frame: block.frame)
            let element = ScreenElement.make(
                label: text,
                role: role,
                frame: block.frame,
                confidence: block.confidence,
                source: .screenOCR
            )
            let dedupeKey = "\(element.label.lowercased())|\(Int(block.frame.x * 200))|\(Int(block.frame.y * 200))"
            guard !seen.contains(dedupeKey) else { continue }
            seen.insert(dedupeKey)
            elements.append(element)
        }
        return elements.sorted { lhs, rhs in
            if abs(lhs.frame.y - rhs.frame.y) > 0.02 { return lhs.frame.y < rhs.frame.y }
            return lhs.frame.x < rhs.frame.x
        }
    }

    public static func normalize(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00a0}", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Role inference from text shape plus box geometry. Deliberately simple: iOS does not give a
    /// third-party app an accessibility tree for another app's UI.
    public static func role(for text: String, frame: NormalizedRect) -> ElementRole {
        let lowered = text.lowercased()
        let wordCount = text.split(separator: " ").count
        if lowered.contains("http://") || lowered.contains("https://") || lowered.contains("www.") {
            return .link
        }
        if lowered.hasPrefix("search") || lowered.contains("поиск") {
            return .searchField
        }
        if lowered.hasSuffix(":") || lowered.contains("enter ") {
            return .textField
        }
        let compact = frame.height < 0.055 && frame.width < 0.6 && wordCount <= 5 && text.count <= 32
        if compact {
            return .button
        }
        if text.count > 90 || wordCount > 14 {
            return .text
        }
        if frame.height > 0.05 && wordCount <= 8 && text.count <= 60 {
            return .heading
        }
        return .text
    }

    /// Picks the element that best matches a label the model asked for, preferring exact matches.
    public static func bestMatch(for label: String, in elements: [ScreenElement]) -> ScreenElement? {
        let target = label.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return nil }
        if let exact = elements.first(where: { $0.label.lowercased() == target }) { return exact }
        if let contains = elements.first(where: { $0.label.lowercased().contains(target) }) { return contains }
        if let reverse = elements.first(where: { target.contains($0.label.lowercased()) && $0.label.count > 2 }) { return reverse }
        return nil
    }
}
#endif
