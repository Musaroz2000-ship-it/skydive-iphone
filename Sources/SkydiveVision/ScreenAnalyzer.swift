#if canImport(Vision)
import Foundation
import SkydiveCore
import CoreGraphics

/// Full pipeline for a ReplayKit frame: OCR → element inference → observation (optionally with a
/// downscaled JPEG for vision models).
public struct ScreenAnalyzer: Sendable {
    public var recognizer: TextRecognizer
    public var includeImageByDefault: Bool
    private static let queue = DispatchQueue(label: "com.skydive.vision", qos: .userInitiated)

    public init(recognizer: TextRecognizer = TextRecognizer(), includeImageByDefault: Bool = false) {
        self.recognizer = recognizer
        self.includeImageByDefault = includeImageByDefault
    }

    public func analyze(_ image: CGImage, includeImage: Bool? = nil, fast: Bool = false) async throws -> Observation {
        try await withCheckedThrowingContinuation { continuation in
            Self.queue.async {
                do {
                    let observation = try analyzeSync(image, includeImage: includeImage ?? includeImageByDefault, fast: fast)
                    continuation.resume(returning: observation)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    public func analyzeSync(_ image: CGImage, includeImage: Bool, fast: Bool = false) throws -> Observation {
        let blocks = try recognizer.recognize(in: image, fast: fast)
        let elements = ElementDetector.elements(from: blocks)
        let text = blocks.map(\.text).joined(separator: "\n")
        let summary = summarize(elements: elements, text: text)
        var imagePayload: String?
        var width: Int?
        var height: Int?
        if includeImage, let small = ImagePreprocessor.downscale(image) {
            imagePayload = ImagePreprocessor.jpegBase64(small)
            width = small.width
            height = small.height
        }
        return Observation(
            source: .screenCapture,
            summary: summary,
            elements: elements,
            text: text,
            context: "iPhone screen capture (ReplayKit broadcast)",
            imageBase64JPEG: imagePayload,
            imageWidth: width,
            imageHeight: height
        )
    }

    public func summarize(elements: [ScreenElement], text: String) -> String {
        guard !elements.isEmpty else {
            return text.isEmpty ? "Screen capture contains no readable text." : "Screen capture with unclassified text."
        }
        let buttons = elements.filter { $0.role == .button || $0.role == .link }.prefix(6).map(\.label)
        let headings = elements.filter { $0.role == .heading }.prefix(3).map(\.label)
        var parts = ["\(elements.count) elements on screen"]
        if !headings.isEmpty { parts.append("headings: \(headings.joined(separator: " / "))") }
        if !buttons.isEmpty { parts.append("controls: \(buttons.joined(separator: " / "))") }
        return parts.joined(separator: "; ")
    }
}
#endif
