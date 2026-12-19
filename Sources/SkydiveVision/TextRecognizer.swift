#if canImport(Vision)
import Foundation
import SkydiveCore
import Vision
import CoreGraphics

public struct RecognizedTextBlock: Sendable, Equatable {
    /// Normalized, origin at the top-left, which is what the rest of the app uses.
    public var frame: SkydiveCore.NormalizedRect
    public var text: String
    public var confidence: Double

    public init(frame: SkydiveCore.NormalizedRect, text: String, confidence: Double) {
        self.frame = frame
        self.text = text
        self.confidence = confidence
    }
}

public struct TextRecognizer: Sendable {
    public var languages: [String]
    public var usesLanguageCorrection: Bool

    public init(languages: [String] = [], usesLanguageCorrection: Bool = true) {
        self.languages = languages
        self.usesLanguageCorrection = usesLanguageCorrection
    }

    public func recognize(in image: CGImage, fast: Bool = false) throws -> [RecognizedTextBlock] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = fast ? .fast : .accurate
        request.usesLanguageCorrection = usesLanguageCorrection
        if #available(iOS 16.0, macOS 13.0, *) {
            request.automaticallyDetectsLanguage = languages.isEmpty
        }
        if !languages.isEmpty {
            request.recognitionLanguages = languages
        }
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])
        try handler.perform([request])
        guard let observations = request.results else { return [] }
        return observations.compactMap { observation -> RecognizedTextBlock? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let box = observation.boundingBox
            // Vision uses a bottom-left origin; flip Y so callers can treat 0 as the top edge.
            let frame = SkydiveCore.NormalizedRect(
                x: Double(box.minX),
                y: Double(1 - box.maxY),
                width: Double(box.width),
                height: Double(box.height)
            )
            let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return RecognizedTextBlock(frame: frame, text: text, confidence: Double(candidate.confidence))
        }
    }
}
#endif
