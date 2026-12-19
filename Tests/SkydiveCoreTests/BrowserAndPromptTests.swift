import XCTest
@testable import SkydiveCore

final class BrowserScriptTests: XCTestCase {
    func testEscapesSingleQuotesAndBackslashes() {
        XCTAssertEqual(BrowserScript.jsString("it's"), "it\\'s")
        XCTAssertEqual(BrowserScript.jsString("a\\b"), "a\\\\b")
        XCTAssertEqual(BrowserScript.jsString("line\nbreak"), "line\\nbreak")
    }

    func testEscapesClosingScriptTag() {
        XCTAssertEqual(BrowserScript.jsString("</script>"), "<\\/script>")
    }

    func testClickPreventsQuoteBreakout() {
        let script = BrowserScript.click(text: "'; alert(1); //")
        // The payload must arrive escaped, so it cannot terminate the JS string literal.
        XCTAssertTrue(script.contains("var target = '\\'; alert(1); //'.toLowerCase()"))
        XCTAssertFalse(script.contains("var target = '';"))
    }

    func testExtractScriptCollectsElementsAndText() {
        let script = BrowserScript.extract()
        XCTAssertTrue(script.contains("__skydive"))
        XCTAssertTrue(script.contains("JSON.stringify"))
        XCTAssertTrue(script.contains("document.querySelectorAll"))
        XCTAssertTrue(script.contains("innerText"))
    }

    func testFillScriptUsesNativeSetter() {
        let script = BrowserScript.fill(field: "Email", value: "a@b.com")
        XCTAssertTrue(script.contains("dispatchEvent"))
        XCTAssertTrue(script.contains("HTMLInputElement.prototype"))
        XCTAssertTrue(script.contains("'Email'"))
    }

    func testClickSelectorUsesQuerySelectorAndEscapesQuotes() {
        let script = BrowserScript.clickSelector("#submit")
        XCTAssertTrue(script.contains("document.querySelector('#submit')"))
        XCTAssertTrue(script.contains("el.click()"))
        let hostile = BrowserScript.clickSelector("a[title='x']")
        XCTAssertFalse(hostile.contains("querySelector('a[title='x']')"))
    }

    func testFillSelectorEscapesValue() {
        let script = BrowserScript.fillSelector("input[name=q]", value: "it's")
        XCTAssertTrue(script.contains("input[name=q]"))
        XCTAssertTrue(script.contains("it\\'s"))
        XCTAssertTrue(script.contains("dispatchEvent"))
    }

    func testScrollDirections() {
        XCTAssertTrue(BrowserScript.scroll(direction: "top").contains("window.scrollTo(0, 0)"))
        XCTAssertTrue(BrowserScript.scroll(direction: "bottom").contains("scrollHeight"))
        XCTAssertTrue(BrowserScript.scroll(direction: "down").contains("scrollBy"))
    }
}

final class BrowserPageParserTests: XCTestCase {
    func testParsesPagePayload() {
        let json = """
        {"url":"https://example.com","title":"Example","text":"Hello world","elements":[
          {"label":"More information","role":"link","x":0.1,"y":0.4,"w":0.3,"h":0.04,"selector":"#more"},
          {"label":"Search","role":"searchField","x":0.1,"y":0.1,"w":0.6,"h":0.05}
        ]}
        """
        guard let page = BrowserPageParser.parse(json: json) else { return XCTFail("parse failed") }
        XCTAssertEqual(page.title, "Example")
        XCTAssertEqual(page.elements.count, 2)
        XCTAssertEqual(page.elements.first?.role, .link)
        XCTAssertEqual(page.elements.first?.source, .browserDOM)

        let observation = BrowserPageParser.observation(from: page)
        XCTAssertEqual(observation.source, .inAppBrowser)
        XCTAssertTrue(observation.context.contains("example.com"))
        XCTAssertTrue(observation.promptDescription().contains("More information"))
    }

    func testParsesErrorPayload() {
        guard let page = BrowserPageParser.parse(json: "{\"elements\":[],\"error\":\"boom\"}") else {
            return XCTFail("parse failed")
        }
        XCTAssertEqual(page.error, "boom")
        XCTAssertTrue(page.elements.isEmpty)
    }

    func testActionResults() {
        XCTAssertEqual(BrowserActionResult.parse("{\"ok\":true,\"label\":\"Next\"}").ok, true)
        XCTAssertEqual(BrowserActionResult.parse("{\"ok\":false,\"reason\":\"missing\"}").message, "missing")
        XCTAssertFalse(BrowserActionResult.parse("not json").ok)
    }
}

final class CapabilityRegistryTests: XCTestCase {
    private let registry = CapabilityRegistry()

    func testInAppOnlySnapshotExcludesExternalActions() {
        let actions = registry.allowedActions(.inAppOnly)
        XCTAssertTrue(actions.contains(.browserSearch))
        XCTAssertTrue(actions.contains(.writeFile))
        XCTAssertFalse(actions.contains(.externalTap))
        XCTAssertFalse(actions.contains(.externalType))
    }

    func testExternalNodeUnlocksExternalActions() {
        var snapshot = DeviceCapabilitySnapshot.inAppOnly
        snapshot.externalNode = .available
        let actions = registry.allowedActions(snapshot)
        XCTAssertTrue(actions.contains(.externalTap))
        XCTAssertTrue(actions.contains(.externalSwipe))
    }

    func testUnavailableShortcutsRemovesAction() {
        var snapshot = DeviceCapabilitySnapshot.inAppOnly
        snapshot.shortcuts = .unavailable("Shortcuts app missing")
        XCTAssertFalse(registry.allowedActions(snapshot).contains(.runShortcut))
    }

    func testPromptSummaryListsAllowedActionsAndLimits() {
        let summary = registry.promptSummary(.inAppOnly)
        XCTAssertTrue(summary.contains("allowed_actions:"))
        XCTAssertTrue(summary.contains("browserSearch"))
        XCTAssertTrue(summary.contains("Safari"))
        XCTAssertTrue(summary.contains("systemAutomation"))
    }

    func testDescriptorsCoverEveryCapability() {
        let descriptors = registry.descriptors(.inAppOnly)
        XCTAssertEqual(Set(descriptors.map(\.id)), Set(CapabilityID.allCases))
    }
}

final class PromptBuilderTests: XCTestCase {
    func testSystemPromptContainsSafetyRules() {
        let prompt = PromptBuilder.system(settings: .default, capabilities: "capabilities:\n- test")
        XCTAssertTrue(prompt.contains("пароли") || prompt.contains("passwords"))
        XCTAssertTrue(prompt.contains("других приложений") || prompt.contains("other apps"))
        XCTAssertTrue(prompt.contains("allowed_actions"))
    }

    func testPlanPromptIncludesGoalAndActions() {
        let prompt = PromptBuilder.plan(goal: "Compare two phones", memory: "user likes tables", allowedActions: [.browserSearch, .browserExtract])
        XCTAssertTrue(prompt.contains("Compare two phones"))
        XCTAssertTrue(prompt.contains("user likes tables"))
        XCTAssertTrue(prompt.contains("browserSearch"))
        XCTAssertTrue(prompt.contains("\"steps\""))
    }

    func testDecisionPromptEmbedsObservation() {
        let observation = Observation(
            source: .inAppBrowser,
            summary: "Results page",
            elements: [.make(label: "Next page", role: .button, frame: NormalizedRect(x: 0.6, y: 0.9, width: 0.2, height: 0.05), source: .browserDOM)],
            text: "Ten results"
        )
        let prompt = PromptBuilder.decision(step: PlanStep(title: "Open results"), observation: observation, history: [], allowedActions: [.browserClick])
        XCTAssertTrue(prompt.contains("Next page"))
        XCTAssertTrue(prompt.contains("Ten results"))
        XCTAssertTrue(prompt.contains("\"done\""))
    }

    func testVerificationPromptIncludesResultStatus() {
        let prompt = PromptBuilder.verification(
            step: PlanStep(title: "Click"),
            action: ActionRequest(kind: .browserClick, parameters: ["text": "Next"]),
            result: ActionResult(status: .succeeded, output: "clicked Next"),
            after: .empty
        )
        XCTAssertTrue(prompt.contains("status=succeeded"))
        XCTAssertTrue(prompt.contains("clicked Next"))
        XCTAssertTrue(prompt.contains("\"success\""))
    }

    func testModelCatalogMergeKeepsFetchedFirstAndAddsCurated() {
        let fetched = [LLMModelDescriptor(id: "custom/one", name: "One", provider: .openRouter, isFree: true)]
        let merged = ModelCatalog.merge(fetched: fetched, provider: .openRouter)
        XCTAssertEqual(merged.first?.id, "custom/one")
        XCTAssertTrue(merged.contains { $0.id == "meta-llama/llama-3.3-70b-instruct:free" })
    }
}

final class VisionHeuristicTests: XCTestCase {
    func testDetectsVisionModelNames() {
        XCTAssertTrue(VisionModelHeuristic.supportsVision(modelID: "qwen/qwen2.5-vl-72b-instruct:free"))
        XCTAssertTrue(VisionModelHeuristic.supportsVision(modelID: "openai/gpt-4o"))
        XCTAssertFalse(VisionModelHeuristic.supportsVision(modelID: "meta-llama/llama-3.3-70b-instruct:free"))
    }
}

final class BroadcastFrameStoreTests: XCTestCase {
    func testWritesAndReadsLatestFrame() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("skydive-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BroadcastFrameStore(directory: directory)
        try store.writeFrame(jpeg: Data([0xFF, 0xD8, 0xFF, 0xD9]), width: 1290, height: 2796)
        let latest = store.readLatest()
        XCTAssertEqual(latest?.jpeg.count, 4)
        XCTAssertEqual(latest?.meta.width, 1290)
        XCTAssertNotNil(store.age())
        try store.writeFrame(jpeg: Data([0x01, 0x02]), width: 100, height: 200)
        XCTAssertEqual(store.readLatest()?.meta.height, 200)
        store.clear()
        XCTAssertNil(store.readLatest())
    }
}
