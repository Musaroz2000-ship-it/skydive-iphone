import XCTest
@testable import SkydiveCore

final class SecurityPolicyTests: XCTestCase {
    private let policy = SecurityPolicy(allowExternalNode: false, autoApproveLowRisk: true)

    func testAllowsLowRiskBrowserWork() {
        let action = ActionRequest(kind: .browserExtract)
        XCTAssertEqual(policy.evaluate(action), .allow)
    }

    func testDeniesPasswordFieldFill() {
        let action = ActionRequest(kind: .browserFill, parameters: ["field": "Password", "value": "hunter2"])
        guard case .deny(let reason) = policy.evaluate(action) else {
            return XCTFail("password fill must be denied")
        }
        XCTAssertTrue(reason.contains("парол") || reason.contains("password"))
    }

    func testDeniesSandboxEscapeInWriteFile() {
        let traversal = ActionRequest(kind: .writeFile, parameters: ["path": "../secret.txt", "content": "x"])
        guard case .deny = policy.evaluate(traversal) else { return XCTFail("traversal must be denied") }
        let absolute = ActionRequest(kind: .writeFile, parameters: ["path": "/etc/passwd", "content": "x"])
        guard case .deny = policy.evaluate(absolute) else { return XCTFail("absolute path must be denied") }
        let fine = ActionRequest(kind: .writeFile, parameters: ["path": "reports/today.md", "content": "x"])
        XCTAssertEqual(policy.evaluate(fine), .allow)
    }

    func testShortcutsAlwaysNeedConfirmation() {
        let action = ActionRequest(kind: .runShortcut, parameters: ["name": "Morning routine"])
        guard case .requireConfirmation = policy.evaluate(action) else {
            return XCTFail("running a shortcut must be confirmed")
        }
    }

    func testExternalNodeIsDeniedWhenDisabled() {
        let action = ActionRequest(kind: .externalTap, parameters: ["element_label": "Settings"])
        guard case .deny(let reason) = policy.evaluate(action) else {
            return XCTFail("external node must be denied when disabled")
        }
        XCTAssertTrue(reason.contains("Mac-узел") || reason.contains("Mac node"))
    }

    func testExternalNodeRequiresConfirmationWhenEnabled() {
        let enabled = SecurityPolicy(allowExternalNode: true, autoApproveLowRisk: true)
        let action = ActionRequest(kind: .externalTap, parameters: ["element_label": "Settings"])
        guard case .requireConfirmation = enabled.evaluate(action) else {
            return XCTFail("external tap must be confirmed even when enabled")
        }
    }

    func testDestructiveClickNeedsConfirmation() {
        let action = ActionRequest(kind: .browserClick, parameters: ["text": "Buy now"])
        guard case .requireConfirmation = policy.evaluate(action) else {
            return XCTFail("destructive click must be confirmed")
        }
    }

    func testDestructiveGoalEscalatesFormActions() {
        let action = ActionRequest(kind: .browserClick, parameters: ["text": "Continue"])
        guard case .requireConfirmation = policy.evaluate(action, goal: "delete my account") else {
            return XCTFail("destructive goal must escalate")
        }
    }

    func testInvalidActionIsDenied() {
        let action = ActionRequest(kind: .browserOpen, parameters: ["url": "not-a-url"])
        guard case .deny = policy.evaluate(action) else { return XCTFail("invalid action must be denied") }
    }

    func testMediumRiskNeedsConfirmationWhenAutoApproveDisabled() {
        let strict = SecurityPolicy(allowExternalNode: false, autoApproveLowRisk: false)
        let action = ActionRequest(kind: .openApp, parameters: ["app": "Safari", "scheme": "safari"])
        guard case .requireConfirmation = strict.evaluate(action) else {
            return XCTFail("medium risk must be confirmed in strict mode")
        }
    }
}
