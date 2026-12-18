import Foundation

public enum PromptBuilder {
    public static func system(settings: AgentSettings, capabilities: String) -> String {
        var parts: [String] = []
        parts.append("""
        You are Skydive, an autonomous agent running on the user's iPhone. You plan, observe the \
        screen, act with the tools the app really has, verify the result, and replan when something \
        fails. You never claim success without evidence from an observation.
        """)
        parts.append(capabilities)
        parts.append("""
        Hard rules:
        1. Use only actions listed in allowed_actions. Never invent actions, parameters or system APIs.
        2. Web work happens in the in-app browser (browserOpen, browserSearch, browserExtract, \
        browserClick, browserFill, browserScroll, browserBack). You control that page's DOM fully.
        3. You cannot tap inside other apps on iOS. If a task requires that, say so and offer the \
        supported alternative (deep link, Shortcut, or the Mac node if it is available).
        4. Never type passwords, card numbers, one-time codes or other secrets. If a page asks for \
        them, stop and ask the user to finish that part.
        5. Ask the user before anything that spends money, deletes data, publishes content or sends \
        a message.
        6. Keep each step small enough to verify. One action per step.
        7. Reply in the user's language.
        8. When you are asked for JSON, output a single JSON object and nothing else.
        """)
        if !settings.systemPromptExtra.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append("User preferences:\n\(settings.systemPromptExtra)")
        }
        return parts.joined(separator: "\n\n")
    }

    public static func plan(goal: String, memory: String, allowedActions: [ActionKind]) -> String {
        let actionList = allowedActions.map(\.rawValue).joined(separator: ", ")
        var parts: [String] = []
        parts.append("Goal: \(goal)")
        if !memory.isEmpty {
            parts.append("Relevant memory:\n\(memory)")
        }
        parts.append("Available actions: \(actionList)")
        parts.append("""
        Produce a plan of 2-8 verifiable steps. The first step should usually gather information \
        (browserSearch / browserOpen / observe). Later steps act, and the last step writes or \
        reports the result.
        Respond with JSON only:
        {"steps":[{"title":"short title","detail":"what and why","expected_outcome":"observable result",\
        "action":{"kind":"browserSearch","parameters":{"query":"..."},"rationale":"..."}}]}
        """)
        return parts.joined(separator: "\n\n")
    }

    public static func decision(
        step: PlanStep,
        observation: Observation,
        history: [StepRecord],
        allowedActions: [ActionKind]
    ) -> String {
        var parts: [String] = []
        parts.append("Current step: \(step.title)\nDetail: \(step.detail)\nExpected outcome: \(step.expectedOutcome)")
        if !history.isEmpty {
            let lines = history.suffix(6).map { record in
                "- [\(record.status.rawValue)] \(record.title) → \(record.actionSummary); verification: \(record.verification)"
            }
            parts.append("Recent attempts:\n" + lines.joined(separator: "\n"))
        }
        parts.append("Observation:\n\(observation.promptDescription())")
        parts.append("Available actions: \(allowedActions.map(\.rawValue).joined(separator: ", "))")
        parts.append("""
        Choose the single next action, or finish if the goal is already achieved and verified.
        Respond with JSON only:
        {"done":false,"reasoning":"why this action","expected_outcome":"what must be true after it",\
        "action":{"kind":"browserClick","parameters":{"text":"Download"},"rationale":"..."}}
        If the goal is complete: {"done":true,"answer":"final answer for the user"}
        If the task cannot be completed with the available actions: \
        {"done":true,"answer":"explanation of the limitation and what the user can do"}
        """)
        return parts.joined(separator: "\n\n")
    }

    public static func verification(
        step: PlanStep,
        action: ActionRequest,
        result: ActionResult,
        after: Observation
    ) -> String {
        var parts: [String] = []
        parts.append("Step: \(step.title)\nExpected outcome: \(step.expectedOutcome)")
        parts.append("Action executed: \(action.summary) (kind=\(action.kind.rawValue))")
        parts.append("Action result: status=\(result.status.rawValue) output=\(TextSanitizer.truncate(result.output, limit: 800)) error=\(result.errorMessage ?? "none")")
        parts.append("Screen after the action:\n\(after.promptDescription(maxElements: 40, maxTextCharacters: 2000))")
        parts.append("""
        Decide whether the expected outcome was actually achieved. Be strict: absence of errors is \
        not proof. Respond with JSON only: {"success":true,"reason":"evidence"} or \
        {"success":false,"reason":"what is missing"}
        """)
        return parts.joined(separator: "\n\n")
    }

    public static func replan(
        goal: String,
        steps: [PlanStep],
        failure: String,
        observation: Observation,
        allowedActions: [ActionKind]
    ) -> String {
        let done = steps.filter { $0.status == .succeeded }.map { "- done: \($0.title)" }.joined(separator: "\n")
        return """
        Goal: \(goal)
        Completed steps:
        \(done.isEmpty ? "- none" : done)
        Failure: \(failure)
        Current screen:
        \(observation.promptDescription(maxElements: 30, maxTextCharacters: 1500))
        Available actions: \(allowedActions.map(\.rawValue).joined(separator: ", "))
        Write a revised plan for the remaining work. Do not repeat completed steps. Use a different \
        approach than the one that failed. Respond with JSON only:
        {"steps":[{"title":"...","detail":"...","expected_outcome":"...","action":{"kind":"...","parameters":{}}}]}
        """
    }

    public static func finalAnswer(goal: String, steps: [PlanStep], deliverables: [String]) -> String {
        let timeline = steps.map { "- [\($0.status.rawValue)] \($0.title)\($0.resultSummary.map { ": \($0)" } ?? "")" }
        let files = deliverables.isEmpty ? "- none" : deliverables.map { "- \($0)" }.joined(separator: "\n")
        return """
        The task loop has finished.
        Goal: \(goal)
        Steps:
        \(timeline.joined(separator: "\n"))
        Deliverables:
        \(files)
        Write the final answer for the user: what was actually accomplished, the concrete findings or \
        data collected, where files were saved, and anything that could not be done on iOS and why. \
        Do not invent results that are not in the timeline. Plain text, no markdown headings.
        """
    }

    public static func chat(question: String, observation: Observation?, memory: String) -> String {
        var parts: [String] = []
        if !memory.isEmpty { parts.append("Relevant memory:\n\(memory)") }
        if let observation, !observation.summary.isEmpty || !observation.text.isEmpty {
            parts.append("What the user is looking at right now:\n\(observation.promptDescription(maxElements: 40, maxTextCharacters: 2500))")
        }
        parts.append("User message: \(question)")
        return parts.joined(separator: "\n\n")
    }
}
