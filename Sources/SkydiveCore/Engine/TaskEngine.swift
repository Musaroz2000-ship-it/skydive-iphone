import Foundation

/// Deterministic fallback used when the model cannot produce a verification verdict. It only
/// accepts an action as successful when the action itself reported success *and* the screen
/// changed or produced output — never on "no error" alone.
public enum VerificationFallback {
    public static func verdict(
        step: PlanStep,
        action: ActionRequest,
        result: ActionResult,
        before: Observation,
        after: Observation
    ) -> VerificationVerdict {
        guard result.status == .succeeded else {
            return VerificationVerdict(success: false, reason: result.errorMessage ?? L10n.t("действие не удалось", "action failed"))
        }
        let beforeLabels = Set(before.elements.map(\.label))
        let afterLabels = Set(after.elements.map(\.label))
        let appeared = afterLabels.subtracting(beforeLabels)
        let disappeared = beforeLabels.subtracting(afterLabels)
        let changed = !appeared.isEmpty || !disappeared.isEmpty
        let hasOutput = !result.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if changed || hasOutput {
            var evidence: [String] = []
            if !appeared.isEmpty { evidence.append(L10n.t("появилось: ", "new on screen: ") + appeared.prefix(3).joined(separator: ", ")) }
            if !disappeared.isEmpty { evidence.append(L10n.t("исчезло: ", "gone: ") + disappeared.prefix(3).joined(separator: ", ")) }
            if hasOutput { evidence.append(L10n.t("вывод: ", "output: ") + TextSanitizer.truncate(result.output, limit: 160)) }
            return VerificationVerdict(success: true, reason: evidence.joined(separator: "; "))
        }
        return VerificationVerdict(success: false, reason: L10n.t("на экране ничего не изменилось, и действие не вернуло вывода", "nothing changed on screen and the action returned no output"))
    }
}

/// The PLAN → OBSERVE → ANALYZE → ACT → VERIFY → REPLAN loop.
public actor TaskEngine {
    public struct Configuration: Sendable {
        public var maxSteps: Int
        public var maxReplans: Int
        public var maxAttemptsPerStep: Int

        public init(maxSteps: Int = 24, maxReplans: Int = 3, maxAttemptsPerStep: Int = 2) {
            self.maxSteps = maxSteps
            self.maxReplans = maxReplans
            self.maxAttemptsPerStep = maxAttemptsPerStep
        }
    }

    private let planner: Planning
    private let executor: ActionExecuting
    private let policy: SecurityPolicy
    private let confirmer: Confirming
    private let logger: AgentLogging
    private let config: Configuration
    private let registry: CapabilityRegistry
    private let emit: @Sendable (AgentEvent) -> Void

    private var stopped = false

    public init(
        planner: Planning,
        executor: ActionExecuting,
        policy: SecurityPolicy,
        confirmer: Confirming,
        logger: AgentLogging = NoopLogger(),
        config: Configuration = Configuration(),
        registry: CapabilityRegistry = CapabilityRegistry(),
        emit: @escaping @Sendable (AgentEvent) -> Void
    ) {
        self.planner = planner
        self.executor = executor
        self.policy = policy
        self.confirmer = confirmer
        self.logger = logger
        self.config = config
        self.registry = registry
        self.emit = emit
    }

    public func stop() {
        stopped = true
    }

    public func run(task: AgentTask, memory: String = "") async -> TaskOutcome {
        stopped = false
        emit(.started(taskID: task.id, goal: task.goal))
        let snapshot = await executor.capabilitySnapshot()
        let allowed = registry.allowedActions(snapshot)

        var completed: [PlanStep] = []
        var plan: [PlanStep] = []
        var records: [StepRecord] = []
        var deliverables: [String] = []
        var replans = 0
        var executedSteps = 0

        emit(.phase(.planning))
        do {
            plan = try await planner.makePlan(goal: task.goal, memory: memory, allowedActions: allowed)
            emit(.planUpdated(completed + plan))
        } catch {
            logger.log(.error, "planning failed: \(error.localizedDescription)")
            return finalize(.failed, L10n.t("Не удалось составить план: \(error.localizedDescription)", "Could not create a plan: \(error.localizedDescription)"), steps: [], deliverables: [], error: error.localizedDescription)
        }

        while !plan.isEmpty {
            if stopped || Task.isCancelled {
                return finalize(.cancelled, L10n.t("Остановлено вами.", "Stopped by you."), steps: completed + plan, deliverables: deliverables)
            }
            if executedSteps >= config.maxSteps {
                return finalize(
                    .failed,
                    L10n.t("Остановлено после \(config.maxSteps) действий без завершения. Возможно, задачу стоит разбить на несколько поменьше.", "Stopped after \(config.maxSteps) actions without finishing. The task may need to be split into smaller goals."),
                    steps: completed + plan,
                    deliverables: deliverables
                )
            }
            executedSteps += 1

            var step = plan[0]
            step.status = .running
            step.attempts += 1
            plan[0] = step
            emit(.stepUpdated(step))

            emit(.phase(.observing))
            let before: Observation
            do {
                before = try await observe(task: task)
            } catch {
                logger.log(.warning, "observation failed: \(error.localizedDescription)")
                before = .empty
            }
            emit(.observation(before))

            emit(.phase(.analyzing))
            let decision: ActionDecision
            do {
                decision = try await planner.decide(step: step, observation: before, history: records, allowedActions: allowed)
            } catch {
                let failure = L10n.t("Модель не смогла выбрать действие: \(error.localizedDescription)", "The model could not choose an action: \(error.localizedDescription)")
                step.status = .failed
                step.resultSummary = failure
                plan[0] = step
                emit(.stepUpdated(step))
                if let recovered = await recover(from: failure, task: task, completed: &completed, plan: &plan, replans: &replans, observation: before, allowed: allowed) {
                    if recovered { continue }
                    return finalize(.failed, failure, steps: completed + plan, deliverables: deliverables, error: failure)
                }
                return finalize(.failed, failure, steps: completed + plan, deliverables: deliverables, error: failure)
            }

            if decision.isDone {
                step.status = .succeeded
                step.resultSummary = decision.answer
                completed.append(step)
                plan.removeFirst()
                emit(.stepUpdated(step))
                let answer = decision.answer ?? L10n.t("Задача выполнена.", "Task complete.")
                return finalize(.completed, answer, steps: completed, deliverables: deliverables)
            }

            guard let rawAction = decision.action else {
                let failure = L10n.t("Модель не вернула действие для этого шага.", "The model returned no action for this step.")
                step.status = .failed
                step.resultSummary = failure
                plan[0] = step
                emit(.stepUpdated(step))
                if let recovered = await recover(from: failure, task: task, completed: &completed, plan: &plan, replans: &replans, observation: before, allowed: allowed) {
                    if recovered { continue }
                }
                return finalize(.failed, failure, steps: completed + plan, deliverables: deliverables, error: failure)
            }

            let action = ActionNormalizer.normalize(rawAction, elements: before.elements)
            switch policy.evaluate(action, goal: task.goal) {
            case .deny(let reason):
                let message = L10n.t("Заблокировано политикой безопасности: \(reason)", "Blocked by the security policy: \(reason)")
                logger.log(.warning, message)
                step.status = .failed
                step.resultSummary = message
                plan[0] = step
                emit(.stepUpdated(step))
                if let recovered = await recover(from: message, task: task, completed: &completed, plan: &plan, replans: &replans, observation: before, allowed: allowed) {
                    if recovered { continue }
                }
                return finalize(.blocked, message, steps: completed + plan, deliverables: deliverables, error: reason)
            case .requireConfirmation(let reason):
                emit(.phase(.waitingForUser))
                let request = ConfirmationRequest(
                    title: action.kind.displayName,
                    detail: "\(reason)\n\n\(action.summary)",
                    action: action
                )
                emit(.confirmationRequested(request))
                let approved = await confirmer.confirm(request)
                emit(.confirmationResolved(id: request.id, approved: approved))
                guard approved else {
                    step.status = .cancelled
                    step.resultSummary = L10n.t("Отклонено пользователем", "Declined by user")
                    plan[0] = step
                    emit(.stepUpdated(step))
                    return finalize(.cancelled, L10n.t("Вы отклонили: \(action.summary)", "You declined: \(action.summary)"), steps: completed + plan, deliverables: deliverables)
                }
            case .allow:
                break
            }

            if stopped || Task.isCancelled {
                return finalize(.cancelled, L10n.t("Остановлено вами.", "Stopped by you."), steps: completed + plan, deliverables: deliverables)
            }

            emit(.phase(.acting))
            emit(.actionStarted(action))
            let result: ActionResult
            do {
                result = try await executor.perform(action)
            } catch {
                result = ActionResult(
                    status: error is CancellationError ? .cancelled : .failed,
                    errorMessage: error.localizedDescription,
                    performedBy: action.kind.rawValue
                )
            }
            emit(.actionFinished(action, result))
            logger.log(result.succeeded ? .info : .warning, "action \(action.kind.rawValue): \(result.status.rawValue) \(result.errorMessage ?? "")")

            if action.kind == .finish {
                step.status = result.succeeded ? .succeeded : .failed
                step.resultSummary = result.output
                completed.append(step)
                plan.removeFirst()
                emit(.stepUpdated(step))
                let answer = result.output.isEmpty ? (decision.answer ?? L10n.t("Задача выполнена.", "Task complete.")) : result.output
                return finalize(result.succeeded ? .completed : .failed, answer, steps: completed, deliverables: deliverables)
            }

            if result.status != .succeeded {
                let failure = result.errorMessage ?? L10n.t("Действие не удалось.", "The action did not succeed.")
                step.status = .failed
                step.resultSummary = failure
                plan[0] = step
                emit(.stepUpdated(step))
                records.append(
                    StepRecord(
                        stepID: step.id,
                        title: step.title,
                        actionSummary: action.summary,
                        status: .failed,
                        observationDigest: before.summary,
                        verification: failure
                    )
                )
                if step.attempts < config.maxAttemptsPerStep {
                    continue
                }
                if let recovered = await recover(from: failure, task: task, completed: &completed, plan: &plan, replans: &replans, observation: before, allowed: allowed) {
                    if recovered { continue }
                }
                return finalize(.failed, failure, steps: completed + plan, deliverables: deliverables, error: failure)
            }

            emit(.phase(.verifying))
            let after: Observation
            if let provided = result.observation {
                after = provided
            } else {
                after = (try? await observe(task: task)) ?? before
            }
            let verdict: VerificationVerdict
            do {
                verdict = try await planner.verify(step: step, action: action, result: result, after: after)
            } catch {
                logger.log(.warning, "verification fell back to heuristics: \(error.localizedDescription)")
                verdict = VerificationFallback.verdict(step: step, action: action, result: result, before: before, after: after)
            }

            records.append(
                StepRecord(
                    stepID: step.id,
                    title: step.title,
                    actionSummary: action.summary,
                    status: verdict.success ? .succeeded : .failed,
                    observationDigest: after.summary,
                    verification: verdict.reason
                )
            )

            if verdict.success {
                step.status = .succeeded
                step.resultSummary = verdict.reason
                completed.append(step)
                plan.removeFirst()
                emit(.stepUpdated(step))
                if let deliverable = deliverableDescription(action: action, result: result) {
                    deliverables.append(deliverable)
                }
                continue
            }

            let failure = L10n.t("Шаг «\(step.title)» не подтверждён: \(verdict.reason)", "Step “\(step.title)” could not be verified: \(verdict.reason)")
            step.status = .failed
            step.resultSummary = failure
            plan[0] = step
            emit(.stepUpdated(step))
            if step.attempts < config.maxAttemptsPerStep {
                continue
            }
            if let recovered = await recover(from: failure, task: task, completed: &completed, plan: &plan, replans: &replans, observation: after, allowed: allowed) {
                if recovered { continue }
            }
            return finalize(.failed, failure, steps: completed + plan, deliverables: deliverables, error: failure)
        }

        let answer: String
        do {
            answer = try await planner.finalAnswer(goal: task.goal, steps: completed, deliverables: deliverables)
        } catch {
            answer = defaultSummary(steps: completed, deliverables: deliverables)
        }
        return finalize(.completed, answer, steps: completed, deliverables: deliverables)
    }

    // MARK: - Helpers

    private func observe(task: AgentTask) async throws -> Observation {
        try await executor.observe(ObservationRequest(includeImage: task.allowScreenImages))
    }

    /// Returns `true` when the plan was replaced and the loop should continue, `false` when the
    /// replan budget is exhausted, and `nil` when replanning threw.
    private func recover(
        from failure: String,
        task: AgentTask,
        completed: inout [PlanStep],
        plan: inout [PlanStep],
        replans: inout Int,
        observation: Observation,
        allowed: [ActionKind]
    ) async -> Bool? {
        guard replans < config.maxReplans else { return false }
        replans += 1
        emit(.phase(.replanning))
        do {
            let revised = try await planner.replan(
                goal: task.goal,
                steps: completed + plan,
                failure: failure,
                observation: observation,
                allowedActions: allowed
            )
            let completedTitles = Set(completed.map { $0.title.lowercased() })
            plan = revised.filter { !completedTitles.contains($0.title.lowercased()) }
            if plan.isEmpty { plan = revised }
            emit(.planUpdated(completed + plan))
            return true
        } catch {
            logger.log(.error, "replan failed: \(error.localizedDescription)")
            return nil
        }
    }

    private func deliverableDescription(action: ActionRequest, result: ActionResult) -> String? {
        switch action.kind {
        case .writeFile:
            return "file: \(action.parameter(ActionParameters.path) ?? "unknown")"
        case .browserExtract:
            return "extracted: \(TextSanitizer.truncate(result.output, limit: 120))"
        case .copyToClipboard:
            return "clipboard"
        default:
            return nil
        }
    }

    private func defaultSummary(steps: [PlanStep], deliverables: [String]) -> String {
        let succeeded = steps.filter { $0.status == .succeeded }.count
        var parts = [L10n.t("Выполнено \(succeeded) из \(steps.count) шагов.", "Completed \(succeeded) of \(steps.count) steps.")]
        if !deliverables.isEmpty {
            parts.append(L10n.t("Файлы: ", "Deliverables: ") + deliverables.joined(separator: ", "))
        }
        return parts.joined(separator: " ")
    }

    private func finalize(
        _ status: TaskOutcomeStatus,
        _ summary: String,
        steps: [PlanStep],
        deliverables: [String],
        error: String? = nil
    ) -> TaskOutcome {
        let outcome = TaskOutcome(status: status, summary: summary, steps: steps, deliverables: deliverables, errorMessage: error)
        switch status {
        case .completed: emit(.phase(.finished))
        case .cancelled: emit(.phase(.cancelled))
        case .failed, .blocked: emit(.phase(.failed))
        }
        emit(.finished(outcome))
        logger.log(status == .completed ? .info : .warning, "task \(status.rawValue): \(TextSanitizer.truncate(summary, limit: 300))")
        return outcome
    }
}
