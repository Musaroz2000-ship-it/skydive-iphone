import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import SkydiveCore

final class ActionNormalizerTests: XCTestCase {
    func testClickAcceptsLabelAlias() {
        let raw = ActionRequest(kind: .browserClick, parameters: ["label": "Скачать"])
        let normalized = ActionNormalizer.normalize(raw)
        XCTAssertEqual(normalized.parameter(ActionParameters.text), "Скачать")
        XCTAssertNil(normalized.validationError())
    }

    func testClickAcceptsElementAliasAndCSS() {
        let element = ActionNormalizer.normalize(
            ActionRequest(kind: .browserClick, parameters: ["element": "Принять"])
        )
        XCTAssertEqual(element.parameter(ActionParameters.text), "Принять")

        let css = ActionNormalizer.normalize(
            ActionRequest(kind: .browserClick, parameters: ["css": "#submit"])
        )
        XCTAssertEqual(css.parameter(ActionParameters.selector), "#submit")
        XCTAssertNil(css.validationError())
    }

    func testClickResolvesElementIDFromObservation() {
        let target = ScreenElement(
            id: "el-7",
            label: "Оформить заказ",
            role: .button,
            frame: SkydiveCore.NormalizedRect(x: 0.1, y: 0.2, width: 0.3, height: 0.05),
            confidence: 0.9,
            source: .browserDOM
        )
        let raw = ActionRequest(kind: .browserClick, parameters: ["element_id": "el-7"])
        let normalized = ActionNormalizer.normalize(raw, elements: [target])
        XCTAssertEqual(normalized.parameter(ActionParameters.text), "Оформить заказ")
        XCTAssertNil(normalized.validationError())
    }

    func testClickWithoutTargetFailsValidation() {
        let raw = ActionRequest(kind: .browserClick, parameters: ["target_kind": "button"])
        let error = ActionNormalizer.normalize(raw).validationError()
        XCTAssertNotNil(error)
        XCTAssertTrue(error?.contains("text") == true)
        XCTAssertTrue(error?.contains("selector") == true)
    }

    func testFillAcceptsTextFieldAndSelector() {
        let aliased = ActionNormalizer.normalize(
            ActionRequest(kind: .browserFill, parameters: ["label": "Поиск", "text": "iphone 15"])
        )
        XCTAssertEqual(aliased.parameter(ActionParameters.fieldLabel), "Поиск")
        XCTAssertEqual(aliased.parameter(ActionParameters.value), "iphone 15")
        XCTAssertNil(aliased.validationError())

        let bySelector = ActionNormalizer.normalize(
            ActionRequest(kind: .browserFill, parameters: ["field": "input[name=q]", "value": "swift"])
        )
        XCTAssertEqual(bySelector.parameter(ActionParameters.selector), "input[name=q]")
        XCTAssertEqual(bySelector.parameter(ActionParameters.value), "swift")
        XCTAssertNil(bySelector.validationError())
    }

    func testFillWithoutValueFails() {
        let raw = ActionRequest(kind: .browserFill, parameters: ["field": "Email"])
        XCTAssertNotNil(ActionNormalizer.normalize(raw).validationError())
    }

    func testURLAliasAndSchemeRepair() {
        let aliased = ActionNormalizer.normalize(
            ActionRequest(kind: .browserOpen, parameters: ["link": "example.com/page"])
        )
        XCTAssertEqual(aliased.parameter(ActionParameters.url), "https://example.com/page")
        XCTAssertNil(aliased.validationError())

        let alreadyAbsolute = ActionNormalizer.normalize(
            ActionRequest(kind: .browserOpen, parameters: ["url": "http://localhost:8080/x"])
        )
        XCTAssertEqual(alreadyAbsolute.parameter(ActionParameters.url), "http://localhost:8080/x")
    }

    func testSearchAndScrollAliases() {
        let search = ActionNormalizer.normalize(
            ActionRequest(kind: .browserSearch, parameters: ["q": "погода москва"])
        )
        XCTAssertEqual(search.parameter(ActionParameters.query), "погода москва")

        let scroll = ActionNormalizer.normalize(
            ActionRequest(kind: .browserScroll, parameters: ["dir": "Вниз"])
        )
        XCTAssertEqual(scroll.parameter(ActionParameters.direction), "down")
        XCTAssertNil(scroll.validationError())
    }

    func testKindResolutionHandlesModelSpellings() {
        XCTAssertEqual(ActionKind.resolve("browser_click"), .browserClick)
        XCTAssertEqual(ActionKind.resolve("BrowserClick"), .browserClick)
        XCTAssertEqual(ActionKind.resolve("click"), .browserClick)
        XCTAssertEqual(ActionKind.resolve("type"), .browserFill)
        XCTAssertEqual(ActionKind.resolve("open"), .browserOpen)
        XCTAssertEqual(ActionKind.resolve("done"), .finish)
        XCTAssertNil(ActionKind.resolve("hack_the_planet"))
    }

    func testSchemaContractCoversEveryRequiredParameter() {
        for kind in ActionKind.allCases {
            let contract = ActionSchema.promptContract(for: [kind])
            for spec in ActionSchema.parameters(for: kind) {
                XCTAssertTrue(contract.contains(spec.name), "contract for \(kind.rawValue) misses \(spec.name)")
            }
        }
    }

    func testWriteFileAliasesKeepSandboxPath() {
        let raw = ActionRequest(kind: .writeFile, parameters: ["filename": "reports/today.md", "text": "итог"])
        let normalized = ActionNormalizer.normalize(raw)
        XCTAssertEqual(normalized.parameter(ActionParameters.path), "reports/today.md")
        XCTAssertEqual(normalized.parameter(ActionParameters.content), "итог")
        XCTAssertNil(normalized.validationError())
    }
}

final class PlannerParameterTests: XCTestCase {
    private var session: URLSession!

    override func setUp() {
        super.setUp()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        session = URLSession(configuration: configuration)
    }

    private func planner() -> LLMAgentPlanner {
        let client = OpenAICompatibleClient(
            provider: .custom,
            baseURL: URL(string: "https://stub.local/v1")!,
            apiKey: "k",
            session: session
        )
        return LLMAgentPlanner(client: client, settings: .default, systemPrompt: "system")
    }

    private func stub(json: String) {
        let sse = "data: {\"choices\":[{\"delta\":{\"content\":\(escaped(json))}}]}\n\ndata: [DONE]\n\n"
        StubURLProtocol.handler = { _ in (200, Data(sse.utf8)) }
    }

    private func escaped(_ text: String) -> String {
        let data = try! JSONSerialization.data(withJSONObject: [text], options: [])
        let array = String(data: data, encoding: .utf8)!
        return String(array.dropFirst().dropLast())
    }

    func testDecisionAcceptsSnakeCaseKindAndAliasedParameter() async throws {
        stub(json: "{\"done\":false,\"reasoning\":\"нужно нажать кнопку\",\"action\":{\"kind\":\"browser_click\",\"label\":\"Скачать\"}}")
        let decision = try await planner().decide(
            step: PlanStep(title: "Скачать файл"),
            observation: .empty,
            history: [],
            allowedActions: [.browserClick]
        )
        XCTAssertEqual(decision.action?.kind, .browserClick)
        XCTAssertEqual(decision.action?.parameters["label"], "Скачать")
        let normalized = ActionNormalizer.normalize(decision.action!)
        XCTAssertEqual(normalized.parameter(ActionParameters.text), "Скачать")
        XCTAssertNil(normalized.validationError())
    }

    func testDecisionReadsArgumentsAndFlatFields() async throws {
        stub(json: "{\"done\":false,\"reasoning\":\"r\",\"action\":{\"kind\":\"browserFill\",\"arguments\":{\"field\":\"q\",\"value\":\"swift\"}}}")
        let decision = try await planner().decide(
            step: PlanStep(title: "Ввести запрос"),
            observation: .empty,
            history: [],
            allowedActions: [.browserFill]
        )
        XCTAssertEqual(decision.action?.parameter(ActionParameters.fieldLabel), "q")
        XCTAssertEqual(decision.action?.parameter(ActionParameters.value), "swift")

        stub(json: "{\"done\":false,\"reasoning\":\"r\",\"action\":{\"kind\":\"browserSearch\",\"query\":\"погода\"}}")
        let flat = try await planner().decide(
            step: PlanStep(title: "Поиск"),
            observation: .empty,
            history: [],
            allowedActions: [.browserSearch]
        )
        XCTAssertEqual(flat.action?.parameter(ActionParameters.query), "погода")
    }
}

final class EngineNormalizationTests: XCTestCase {
    func testEngineNormalizesAliasedClickBeforeExecution() async {
        let planner = FakePlanner(
            plan: [PlanStep(title: "Нажать «Скачать»")],
            decisions: [ActionDecision(action: ActionRequest(kind: .browserClick, parameters: ["label": "Скачать"]))],
            verdicts: [VerificationVerdict(success: true, reason: "ok")]
        )
        let executor = FakeExecutor(results: [ActionResult(status: .succeeded, output: "clicked")])
        let collector = EventCollector()
        let engine = TaskEngine(
            planner: planner,
            executor: executor,
            policy: SecurityPolicy(allowExternalNode: false, autoApproveLowRisk: true),
            confirmer: AutoApproveConfirmer(),
            emit: { collector.record($0) }
        )

        let outcome = await engine.run(task: AgentTask(goal: "Скачать отчёт"))

        XCTAssertEqual(outcome.status, .completed)
        XCTAssertEqual(executor.performed.first?.parameter(ActionParameters.text), "Скачать")
    }

    func testEngineBlocksInvalidClickInsteadOfExecutingIt() async {
        let planner = FakePlanner(
            plan: [PlanStep(title: "Нажать что-нибудь")],
            decisions: [ActionDecision(action: ActionRequest(kind: .browserClick, parameters: ["unexpected": "value"]))],
            verdicts: []
        )
        let executor = FakeExecutor(results: [ActionResult(status: .succeeded)])
        let collector = EventCollector()
        let engine = TaskEngine(
            planner: planner,
            executor: executor,
            policy: SecurityPolicy(allowExternalNode: false, autoApproveLowRisk: true),
            confirmer: AutoApproveConfirmer(),
            config: TaskEngine.Configuration(maxReplans: 0, maxAttemptsPerStep: 1),
            emit: { collector.record($0) }
        )

        let outcome = await engine.run(task: AgentTask(goal: "Нажать"))

        XCTAssertEqual(outcome.status, .blocked)
        XCTAssertTrue(executor.performed.isEmpty)
    }
}
