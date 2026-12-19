import XCTest
@testable import SkydiveCore

final class LocalizationTests: XCTestCase {
    override func setUp() {
        super.setUp()
        L10n.language = .ru
    }

    override func tearDown() {
        L10n.language = .ru
        super.tearDown()
    }

    func testDefaultLanguageIsRussian() {
        XCTAssertEqual(AppLanguage.ru.displayName, "Русский")
        XCTAssertEqual(L10n.language, .ru)
    }

    func testSwitchingLanguageChangesUserFacingStrings() {
        let russian = ActionKind.browserClick.displayName
        XCTAssertEqual(russian, "Нажать элемент")
        L10n.language = .en
        XCTAssertEqual(ActionKind.browserClick.displayName, "Click element")
        XCTAssertEqual(TaskPhase.planning.displayName, "Planning")
        L10n.language = .ru
        XCTAssertEqual(TaskPhase.planning.displayName, "Планирование")
    }

    func testValidationMessagesFollowLanguage() {
        let action = ActionRequest(kind: .browserClick, parameters: [:])
        XCTAssertEqual(action.validationError(), "нужен один из параметров: text, selector или element_id")
        L10n.language = .en
        XCTAssertEqual(action.validationError(), "one of text, selector or element_id is required")
    }

    func testSystemPromptCarriesLanguageDirective() {
        let prompt = PromptBuilder.system(settings: .default, capabilities: "capabilities:")
        XCTAssertTrue(prompt.contains("Отвечай только на русском языке"))
        var englishSettings = AgentSettings.default
        englishSettings.language = .en
        let english = PromptBuilder.system(settings: englishSettings, capabilities: "capabilities:")
        XCTAssertTrue(english.contains("Always answer in English"))
    }

    func testDecisionPromptPublishesParameterContract() {
        let prompt = PromptBuilder.decision(
            step: PlanStep(title: "Нажать кнопку"),
            observation: .empty,
            history: [],
            allowedActions: [.browserClick, .browserFill]
        )
        XCTAssertTrue(prompt.contains("browserClick"))
        XCTAssertTrue(prompt.contains("text"))
        XCTAssertTrue(prompt.contains("selector"))
        XCTAssertTrue(prompt.contains("element_id"))
        XCTAssertTrue(prompt.contains("value"))
    }

    func testLanguageGuardFlagsEnglishForRussianUsers() {
        let english = "The page contains three sections about battery life and charging speed for both phones."
        XCTAssertTrue(LanguageGuard.needsTranslation(english, for: .ru))
        let russian = "На странице три раздела о времени работы и скорости зарядки обоих телефонов."
        XCTAssertFalse(LanguageGuard.needsTranslation(russian, for: .ru))
        XCTAssertTrue(LanguageGuard.needsTranslation(russian, for: .en))
        XCTAssertFalse(LanguageGuard.needsTranslation("ok", for: .ru))
        XCTAssertFalse(LanguageGuard.needsTranslation("https://example.com/a/b/c", for: .ru))
    }

    func testTimingCollectorAveragesFirstToken() {
        let collector = TimingCollector(limit: 3)
        collector.record(LLMTiming(stage: "chat", firstTokenMilliseconds: 400, totalMilliseconds: 1200))
        collector.record(LLMTiming(stage: "chat", firstTokenMilliseconds: 600, totalMilliseconds: 1500))
        XCTAssertEqual(collector.averageFirstTokenMilliseconds(), 500)
        XCTAssertEqual(collector.recent.count, 2)
        XCTAssertTrue(collector.recent.first!.diagnosticLine.contains("первый токен"))
        collector.record(LLMTiming(stage: "decide", firstTokenMilliseconds: nil, totalMilliseconds: 300))
        collector.record(LLMTiming(stage: "verify", firstTokenMilliseconds: 100, totalMilliseconds: 400))
        XCTAssertEqual(collector.recent.count, 3)
        collector.reset()
        XCTAssertTrue(collector.recent.isEmpty)
    }

    func testSettingsDecodeKeepsDefaultsForMissingKeys() throws {
        let legacy = """
        {"provider":"openRouter","model":"m","customBaseURL":"","temperature":0.3,"maxTokens":900,
         "maxSteps":10,"maxReplans":2,"sendScreenImages":true,"autoApproveLowRisk":false,
         "speakAnswers":false,"speechRate":0.5,"externalNodeEnabled":false,"externalNodeURL":"http://x",
         "externalBundleID":"b","backgroundAutomationEnabled":false,"searchEngine":"bing","systemPromptExtra":""}
        """
        let decoded = try JSONDecoder().decode(AgentSettings.self, from: Data(legacy.utf8))
        XCTAssertEqual(decoded.model, "m")
        XCTAssertEqual(decoded.searchEngine, .bing)
        XCTAssertEqual(decoded.language, .ru)
        XCTAssertTrue(decoded.autoTranslateAnswers)
    }

    func testScalarStringFlattensModelValues() {
        XCTAssertEqual(JSONObject.scalarString(true), "true")
        XCTAssertEqual(JSONObject.scalarString(3), "3")
        XCTAssertEqual(JSONObject.scalarString(" text "), " text ")
        XCTAssertEqual(JSONObject.scalarString(["a", "b"]), "a, b")
        XCTAssertEqual(JSONObject.scalarString(["label": "Скачать"]), "Скачать")
        XCTAssertNil(JSONObject.scalarString(NSNull()))
        XCTAssertNil(JSONObject.scalarString("   "))
    }

    func testStringMapHandlesBooleansAndNumbers() {
        let object = JSONObject(["parameters": ["text": "ok", "count": 2, "flag": true]])!
        let map = object.stringMap("parameters")
        XCTAssertEqual(map["text"], "ok")
        XCTAssertEqual(map["count"], "2")
        XCTAssertEqual(map["flag"], "true")
    }
}
