#if canImport(Vision)
import XCTest
@testable import SkydiveVision
import SkydiveCore

final class ElementDetectorTests: XCTestCase {
    private func block(_ text: String, x: Double, y: Double, w: Double = 0.3, h: Double = 0.04, confidence: Double = 0.9) -> RecognizedTextBlock {
        RecognizedTextBlock(
            frame: NormalizedRect(x: x, y: y, width: w, height: h),
            text: text,
            confidence: confidence
        )
    }

    func testCompactLabelsBecomeButtons() {
        let elements = ElementDetector.elements(from: [
            block("Sign in", x: 0.3, y: 0.5, w: 0.2),
            block("A long paragraph of body copy that keeps going and going well past ninety characters in total length so it is classified as text", x: 0.05, y: 0.7, w: 0.9, h: 0.1)
        ])
        XCTAssertEqual(elements.first?.role, .button)
        XCTAssertEqual(elements.last?.role, .text)
    }

    func testLinksAndSearchFieldsAreRecognised() {
        let elements = ElementDetector.elements(from: [
            block("https://example.com/docs", x: 0.1, y: 0.2, w: 0.5, h: 0.05),
            block("Search the web", x: 0.1, y: 0.4, w: 0.6, h: 0.05)
        ])
        XCTAssertTrue(elements.contains { $0.role == .link })
        XCTAssertTrue(elements.contains { $0.role == .searchField })
    }

    func testDuplicatesAreCollapsed() {
        let elements = ElementDetector.elements(from: [
            block("Continue", x: 0.4, y: 0.8),
            block("Continue", x: 0.401, y: 0.801)
        ])
        XCTAssertEqual(elements.count, 1)
    }

    func testLowConfidenceBlocksAreDropped() {
        let elements = ElementDetector.elements(from: [block("noise", x: 0.1, y: 0.1, confidence: 0.05)])
        XCTAssertTrue(elements.isEmpty)
    }

    func testSensitiveLabelsAreMarkedAndRedacted() {
        let elements = ElementDetector.elements(from: [block("Password", x: 0.1, y: 0.3, w: 0.25)])
        XCTAssertEqual(elements.first?.isSecure, true)
        let observation = Observation(source: .screenCapture, elements: elements, text: "Password\nhunter2")
        XCTAssertFalse(observation.promptDescription().contains("hunter2"))
        XCTAssertFalse(observation.promptDescription().contains("Password"))
    }

    func testBestMatchPrefersExactLabel() {
        let elements = ElementDetector.elements(from: [
            block("Next", x: 0.5, y: 0.2),
            block("Next page", x: 0.5, y: 0.6)
        ])
        XCTAssertEqual(ElementDetector.bestMatch(for: "Next", in: elements)?.label, "Next")
        XCTAssertEqual(ElementDetector.bestMatch(for: "page", in: elements)?.label, "Next page")
        XCTAssertNil(ElementDetector.bestMatch(for: "Nonexistent", in: elements))
    }

    func testScreenDiffReportsChanges() {
        let before = Observation(
            source: .screenCapture,
            elements: [.make(label: "Home", role: .button, frame: NormalizedRect(x: 0, y: 0, width: 0.2, height: 0.05), source: .screenOCR)]
        )
        let after = Observation(
            source: .screenCapture,
            elements: [
                .make(label: "Home", role: .button, frame: NormalizedRect(x: 0, y: 0, width: 0.2, height: 0.05), source: .screenOCR),
                .make(label: "Results", role: .heading, frame: NormalizedRect(x: 0, y: 0.1, width: 0.4, height: 0.05), source: .screenOCR)
            ]
        )
        let diff = ScreenDiffEngine.diff(before: before, after: after)
        XCTAssertEqual(diff.appeared.count, 1)
        XCTAssertTrue(diff.disappeared.isEmpty)
        XCTAssertEqual(diff.unchangedCount, 1)
        XCTAssertTrue(diff.summary.contains("Results"))
    }

    func testNormalizeCollapsesWhitespace() {
        XCTAssertEqual(ElementDetector.normalize("  Hello\u{00a0}  world \n"), "Hello world")
    }
}
#endif
