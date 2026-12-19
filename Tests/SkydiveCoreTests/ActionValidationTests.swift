import XCTest
@testable import SkydiveCore

final class ActionValidationTests: XCTestCase {
    func testBrowserOpenRequiresAbsoluteHTTPURL() {
        XCTAssertNil(ActionRequest(kind: .browserOpen, parameters: ["url": "https://example.com"]).validationError())
        XCTAssertNotNil(ActionRequest(kind: .browserOpen, parameters: ["url": "example.com"]).validationError())
        XCTAssertNotNil(ActionRequest(kind: .browserOpen, parameters: ["url": "javascript:alert(1)"]).validationError())
        XCTAssertNotNil(ActionRequest(kind: .browserOpen, parameters: [:]).validationError())
    }

    func testClickNeedsTextOrSelector() {
        XCTAssertNil(ActionRequest(kind: .browserClick, parameters: ["text": "Next"]).validationError())
        XCTAssertNil(ActionRequest(kind: .browserClick, parameters: ["selector": "#next"]).validationError())
        XCTAssertNotNil(ActionRequest(kind: .browserClick, parameters: [:]).validationError())
    }

    func testScrollDirectionIsConstrained() {
        XCTAssertNil(ActionRequest(kind: .browserScroll, parameters: ["direction": "down"]).validationError())
        XCTAssertNotNil(ActionRequest(kind: .browserScroll, parameters: ["direction": "sideways"]).validationError())
    }

    func testFillRequiresFieldAndValue() {
        XCTAssertNil(ActionRequest(kind: .browserFill, parameters: ["field": "Email", "value": "a@b.c"]).validationError())
        XCTAssertNotNil(ActionRequest(kind: .browserFill, parameters: ["field": "Email"]).validationError())
    }

    func testExternalTapRequiresLabel() {
        XCTAssertNil(ActionRequest(kind: .externalTap, parameters: ["element_label": "Settings"]).validationError())
        XCTAssertNotNil(ActionRequest(kind: .externalTap, parameters: [:]).validationError())
    }

    func testSummaryIsHumanReadable() {
        let action = ActionRequest(kind: .browserSearch, parameters: ["query": "swift concurrency"])
        XCTAssertEqual(action.summary, L10n.t("Поиск «swift concurrency»", "Search “swift concurrency”"))
    }

    func testURLValidator() {
        XCTAssertTrue(URLValidator.isWebURL("http://localhost:8080/x"))
        XCTAssertFalse(URLValidator.isWebURL("shortcuts://run-shortcut"))
        XCTAssertEqual(URLValidator.scheme(of: "shortcuts://x"), "shortcuts")
    }
}
