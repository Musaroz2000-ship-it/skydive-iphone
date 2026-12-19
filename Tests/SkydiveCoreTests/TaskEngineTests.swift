import XCTest
@testable import SkydiveCore

final class FakePlanner: Planning, @unchecked Sendable {
    var plan: [PlanStep]
    var decisions: [ActionDecision]
    var verdicts: [VerificationVerdict]
    var replanSteps: [PlanStep]?
    var replanError: Error?
    var finalText: String
    var finalError: Error?
    private(set) var replanCalls = 0

    init(
        plan: [PlanStep],
        decisions: [ActionDecision],
        verdicts: [VerificationVerdict] = [],
        replanSteps: [PlanStep]? = nil,
        finalText: String = "All done."
    ) {
        self.plan = plan
        self.decisions = decisions
        self.verdicts = verdicts
        self.replanSteps = replanSteps
        self.finalText = finalText
    }

    func makePlan(goal: String, memory: String, allowedActions: [ActionKind]) async throws -> [PlanStep] {
        plan
    }

    func decide(step: PlanStep, observation: Observation, history: [StepRecord], allowedActions: [ActionKind]) async throws -> ActionDecision {
        if decisions.isEmpty { return ActionDecision(isDone: true, answer: "Nothing left to do.") }
        return decisions.removeFirst()
    }

    func verify(step: PlanStep, action: ActionRequest, result: ActionResult, after: Observation) async throws -> VerificationVerdict {
        if verdicts.isEmpty { return VerificationVerdict(success: true, reason: "ok") }
        return verdicts.removeFirst()
    }

    func replan(goal: String, steps: [PlanStep], failure: String, observation: Observation, allowedActions: [ActionKind]) async throws -> [PlanStep] {
        replanCalls += 1
        if let replanError { throw replanError }
        return replanSteps ?? [PlanStep(title: "Recovered step", detail: "retry differently")]
    }

    func finalAnswer(goal: String, steps: [PlanStep], deliverables: [String]) async throws -> String {
        if let finalError { throw finalError }
        return finalText
    }
}

final class FakeExecutor: ActionExecuting, @unchecked Sendable {
    var snapshot: DeviceCapabilitySnapshot
    var observations: [Observation]
    var results: [ActionResult]
    var performDelay: UInt64 = 0
    private(set) var performed: [ActionRequest] = []
    private let lock = NSLock()

    init(
        snapshot: DeviceCapabilitySnapshot = .inAppOnly,
        observations: [Observation] = [],
        results: [ActionResult] = []
    ) {
        self.snapshot = snapshot
        self.observations = observations
        self.results = results
    }

    func observe(_ request: ObservationRequest) async throws -> Observation {
        lock.lock(); defer { lock.unlock() }
        if observations.isEmpty {
            return Observation(
                source: .inAppBrowser,
                summary: "Search results",
                elements: [
                    .make(label: "Example Domain", role: .heading, frame: NormalizedRect(x: 0.1, y: 0.2, width: 0.6, height: 0.05), source: .browserDOM)
                ],
                text: "Example Domain"
            )
        }
        return observations.removeFirst()
    }

    func perform(_ action: ActionRequest) async throws -> ActionResult {
        lock.lock()
        performed.append(action)
        let result = results.isEmpty ? ActionResult(status: .succeeded, output: "ok", performedBy: action.kind.rawValue) : results.removeFirst()
        lock.unlock()
        if performDelay > 0 {
            try await Task.sleep(nanoseconds: performDelay)
        }
        return result
    }

    func capabilitySnapshot() async -> DeviceCapabilitySnapshot { snapshot }
}

final class EventCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [AgentEvent] = []

    func record(_ event: AgentEvent) {
        lock.lock(); defer { lock.unlock() }
        storage.append(event)
    }

    var events: [AgentEvent] {
        lock.lock(); defer { lock.unlock() }
        return storage
    }

    var outcome: TaskOutcome? {
        for case .finished(let outcome) in events { return outcome }
        return nil
    }

    var phases: [TaskPhase] {
        events.compactMap { event in
            if case .phase(let phase) = event { return phase }
            return nil
        }
    }
}

final class TaskEngineTests: XCTestCase {
    private func makeEngine(
        planner: FakePlanner,
        executor: FakeExecutor,
        policy: SecurityPolicy = SecurityPolicy(allowExternalNode: false, autoApproveLowRisk: true),
        confirmer: Confirming = AutoApproveConfirmer(),
        config: TaskEngine.Configuration = TaskEngine.Configuration(),
        collector: EventCollector
    ) -> TaskEngine {
        TaskEngine(
            planner: planner,
            executor: executor,
            policy: policy,
            confirmer: confirmer,
            config: config,
            emit: { event in collector.record(event) }
        )
    }

    func testHappyPathCompletesBothSteps() async {
        let planner = FakePlanner(
            plan: [PlanStep(title: "Search the web"), PlanStep(title: "Extract results")],
            decisions: [
                ActionDecision(action: ActionRequest(kind: .browserSearch, parameters: ["query": "example"]), expectedOutcome: "results shown"),
                ActionDecision(action: ActionRequest(kind: .browserExtract), expectedOutcome: "text captured")
            ],
            verdicts: [VerificationVerdict(success: true, reason: "results visible"), VerificationVerdict(success: true, reason: "text captured")]
        )
        let executor = FakeExecutor(results: [
            ActionResult(status: .succeeded, output: "navigated"),
            ActionResult(status: .succeeded, output: "Example Domain")
        ])
        let collector = EventCollector()
        let engine = makeEngine(planner: planner, executor: executor, collector: collector)

        let outcome = await engine.run(task: AgentTask(goal: "Research example.com"))

        XCTAssertEqual(outcome.status, .completed)
        XCTAssertEqual(outcome.summary, "All done.")
        XCTAssertEqual(executor.performed.map(\.kind), [.browserSearch, .browserExtract])
        XCTAssertEqual(outcome.steps.filter { $0.status == .succeeded }.count, 2)
        XCTAssertTrue(collector.phases.contains(.planning))
        XCTAssertTrue(collector.phases.contains(.observing))
        XCTAssertTrue(collector.phases.contains(.acting))
        XCTAssertTrue(collector.phases.contains(.verifying))
    }

    func testModelCanFinishImmediately() async {
        let planner = FakePlanner(
            plan: [PlanStep(title: "Answer")],
            decisions: [ActionDecision(isDone: true, answer: "It is 42.")]
        )
        let collector = EventCollector()
        let engine = makeEngine(planner: planner, executor: FakeExecutor(), collector: collector)

        let outcome = await engine.run(task: AgentTask(goal: "What is the answer?"))

        XCTAssertEqual(outcome.status, .completed)
        XCTAssertEqual(outcome.summary, "It is 42.")
    }

    func testFailedVerificationRetriesThenReplans() async {
        let planner = FakePlanner(
            plan: [PlanStep(title: "Click Download")],
            decisions: [
                ActionDecision(action: ActionRequest(kind: .browserClick, parameters: ["text": "Download"])),
                ActionDecision(action: ActionRequest(kind: .browserClick, parameters: ["text": "Download"])),
                ActionDecision(action: ActionRequest(kind: .browserClick, parameters: ["text": "Get file"]))
            ],
            verdicts: [
                VerificationVerdict(success: false, reason: "no file appeared"),
                VerificationVerdict(success: false, reason: "still no file"),
                VerificationVerdict(success: true, reason: "file downloaded")
            ],
            replanSteps: [PlanStep(title: "Use alternate download link")]
        )
        let executor = FakeExecutor(results: [
            ActionResult(status: .succeeded, output: "clicked"),
            ActionResult(status: .succeeded, output: "clicked"),
            ActionResult(status: .succeeded, output: "clicked")
        ])
        let collector = EventCollector()
        let engine = makeEngine(planner: planner, executor: executor, collector: collector)

        let outcome = await engine.run(task: AgentTask(goal: "Download the report"))

        XCTAssertEqual(outcome.status, .completed)
        XCTAssertEqual(planner.replanCalls, 1)
        XCTAssertTrue(collector.phases.contains(.replanning))
    }

    func testRepeatedFailureWithoutReplanBudgetFails() async {
        let planner = FakePlanner(
            plan: [PlanStep(title: "Click")],
            decisions: Array(repeating: ActionDecision(action: ActionRequest(kind: .browserClick, parameters: ["text": "Go"])), count: 6),
            verdicts: Array(repeating: VerificationVerdict(success: false, reason: "nothing happened"), count: 6),
            replanSteps: [PlanStep(title: "Retry")]
        )
        let executor = FakeExecutor(results: Array(repeating: ActionResult(status: .succeeded, output: "clicked"), count: 6))
        let collector = EventCollector()
        let engine = makeEngine(
            planner: planner,
            executor: executor,
            config: TaskEngine.Configuration(maxSteps: 10, maxReplans: 1, maxAttemptsPerStep: 1),
            collector: collector
        )

        let outcome = await engine.run(task: AgentTask(goal: "Click forever"))

        XCTAssertEqual(outcome.status, .failed)
        XCTAssertNotNil(outcome.errorMessage)
    }

    func testDeclinedConfirmationCancelsTask() async {
        let planner = FakePlanner(
            plan: [PlanStep(title: "Run a shortcut")],
            decisions: [ActionDecision(action: ActionRequest(kind: .runShortcut, parameters: ["name": "Delete notes"]))]
        )
        let collector = EventCollector()
        let engine = makeEngine(
            planner: planner,
            executor: FakeExecutor(),
            confirmer: DenyAllConfirmer(),
            collector: collector
        )

        let outcome = await engine.run(task: AgentTask(goal: "Run my shortcut"))

        XCTAssertEqual(outcome.status, .cancelled)
        XCTAssertTrue(collector.events.contains { event in
            if case .confirmationRequested = event { return true }
            return false
        })
    }

    func testPolicyDenialBlocksExternalActions() async {
        let planner = FakePlanner(
            plan: [PlanStep(title: "Tap in Settings")],
            decisions: [ActionDecision(action: ActionRequest(kind: .externalTap, parameters: ["element_label": "Wi-Fi"]))]
        )
        planner.replanError = PlannerError.invalidPlan("cannot replan")
        let collector = EventCollector()
        let engine = makeEngine(planner: planner, executor: FakeExecutor(), collector: collector)

        let outcome = await engine.run(task: AgentTask(goal: "Open Wi-Fi settings"))

        XCTAssertEqual(outcome.status, .blocked)
    }

    func testStopDuringRunCancels() async {
        let planner = FakePlanner(
            plan: [PlanStep(title: "Search"), PlanStep(title: "Extract")],
            decisions: [
                ActionDecision(action: ActionRequest(kind: .browserSearch, parameters: ["query": "x"])),
                ActionDecision(action: ActionRequest(kind: .browserExtract))
            ],
            verdicts: [VerificationVerdict(success: true, reason: "ok"), VerificationVerdict(success: true, reason: "ok")]
        )
        let executor = FakeExecutor(results: [
            ActionResult(status: .succeeded, output: "ok"),
            ActionResult(status: .succeeded, output: "ok")
        ])
        executor.performDelay = 200_000_000
        let collector = EventCollector()
        let engine = makeEngine(planner: planner, executor: executor, collector: collector)

        let runTask = Task { await engine.run(task: AgentTask(goal: "Slow task")) }
        try? await Task.sleep(nanoseconds: 50_000_000)
        await engine.stop()
        let outcome = await runTask.value

        XCTAssertEqual(outcome.status, .cancelled)
    }

    func testStepLimitStopsRun() async {
        let planner = FakePlanner(
            plan: [PlanStep(title: "One"), PlanStep(title: "Two"), PlanStep(title: "Three")],
            decisions: Array(repeating: ActionDecision(action: ActionRequest(kind: .browserExtract)), count: 3),
            verdicts: Array(repeating: VerificationVerdict(success: true, reason: "ok"), count: 3)
        )
        let collector = EventCollector()
        let engine = makeEngine(
            planner: planner,
            executor: FakeExecutor(),
            config: TaskEngine.Configuration(maxSteps: 1, maxReplans: 0, maxAttemptsPerStep: 1),
            collector: collector
        )

        let outcome = await engine.run(task: AgentTask(goal: "Too much"))

        XCTAssertEqual(outcome.status, .failed)
        XCTAssertTrue(outcome.summary.contains("Остановлено после 1") || outcome.summary.contains("Stopped after 1"))
    }

    func testFinalAnswerFallsBackWhenModelFails() async {
        let planner = FakePlanner(
            plan: [PlanStep(title: "Extract")],
            decisions: [ActionDecision(action: ActionRequest(kind: .browserExtract))],
            verdicts: [VerificationVerdict(success: true, reason: "ok")]
        )
        planner.finalError = LLMError.emptyResponse
        let collector = EventCollector()
        let engine = makeEngine(planner: planner, executor: FakeExecutor(), collector: collector)

        let outcome = await engine.run(task: AgentTask(goal: "Extract"))

        XCTAssertEqual(outcome.status, .completed)
        XCTAssertTrue(outcome.summary.contains("Выполнено 1 из 1") || outcome.summary.contains("Completed 1 of 1"))
    }

    func testFileWriteBecomesDeliverable() async {
        let planner = FakePlanner(
            plan: [PlanStep(title: "Save report")],
            decisions: [ActionDecision(action: ActionRequest(kind: .writeFile, parameters: ["path": "reports/today.md", "content": "# Report"]))],
            verdicts: [VerificationVerdict(success: true, reason: "file written")]
        )
        let collector = EventCollector()
        let engine = makeEngine(planner: planner, executor: FakeExecutor(), collector: collector)

        let outcome = await engine.run(task: AgentTask(goal: "Save a report"))

        XCTAssertEqual(outcome.status, .completed)
        XCTAssertTrue(outcome.deliverables.contains { $0.contains("reports/today.md") })
    }
}

final class VerificationFallbackTests: XCTestCase {
    func testFailsWhenNothingChanged() {
        let before = Observation(source: .inAppBrowser, elements: [.make(label: "Home", role: .button, frame: NormalizedRect(x: 0, y: 0, width: 0.2, height: 0.05), source: .browserDOM)])
        let verdict = VerificationFallback.verdict(
            step: PlanStep(title: "Click"),
            action: ActionRequest(kind: .browserClick, parameters: ["text": "Home"]),
            result: ActionResult(status: .succeeded, output: ""),
            before: before,
            after: before
        )
        XCTAssertFalse(verdict.success)
    }

    func testSucceedsWhenScreenChanged() {
        let before = Observation(source: .inAppBrowser, elements: [.make(label: "Home", role: .button, frame: NormalizedRect(x: 0, y: 0, width: 0.2, height: 0.05), source: .browserDOM)])
        let after = Observation(source: .inAppBrowser, elements: [.make(label: "Results", role: .heading, frame: NormalizedRect(x: 0, y: 0.1, width: 0.3, height: 0.05), source: .browserDOM)])
        let verdict = VerificationFallback.verdict(
            step: PlanStep(title: "Search"),
            action: ActionRequest(kind: .browserSearch, parameters: ["query": "x"]),
            result: ActionResult(status: .succeeded, output: ""),
            before: before,
            after: after
        )
        XCTAssertTrue(verdict.success)
        XCTAssertTrue(verdict.reason.contains("Results"))
    }

    func testFailsWhenActionFailed() {
        let verdict = VerificationFallback.verdict(
            step: PlanStep(title: "Click"),
            action: ActionRequest(kind: .browserClick, parameters: ["text": "X"]),
            result: ActionResult(status: .failed, errorMessage: "no element"),
            before: .empty,
            after: .empty
        )
        XCTAssertFalse(verdict.success)
        XCTAssertEqual(verdict.reason, "no element")
    }
}
