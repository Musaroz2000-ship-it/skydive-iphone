import XCTest
@testable import SkydiveCore

final class SecureContentTests: XCTestCase {
    func testRedactsValueOnLineAfterBareLabel() {
        let redacted = SecureContentDetector.redact("Password\nhunter2\nContinue")
        XCTAssertFalse(redacted.contains("hunter2"))
        XCTAssertFalse(redacted.contains("Password"))
        XCTAssertTrue(redacted.contains("Continue"))
    }

    func testRedactsInlineValue() {
        let redacted = SecureContentDetector.redact("Password: hunter2")
        XCTAssertFalse(redacted.contains("hunter2"))
    }

    func testKeepsUnrelatedText() {
        let text = "Weather\nSunny 21°\nSave"
        XCTAssertEqual(SecureContentDetector.redact(text), text)
    }

    func testBareLabelDoesNotSwallowParagraphAfterBlankLine() {
        let redacted = SecureContentDetector.redact("Password\n\nSearch results")
        XCTAssertTrue(redacted.contains("Search results"))
    }

    func testPromptDescriptionHidesSecureElements() {
        let element = ScreenElement.make(label: "Password", role: .textField, frame: NormalizedRect(x: 0.1, y: 0.3, width: 0.5, height: 0.05), source: .screenOCR)
        let observation = Observation(source: .screenCapture, elements: [element], text: "Password\nhunter2")
        let description = observation.promptDescription()
        XCTAssertFalse(description.contains("hunter2"))
        XCTAssertFalse(description.contains("label=\"Password\""))
    }
}
