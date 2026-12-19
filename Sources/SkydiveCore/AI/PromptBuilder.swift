import Foundation

public enum PromptBuilder {
    public static func system(settings: AgentSettings, capabilities: String) -> String {
        var parts: [String] = []
        parts.append(L10n.t("""
        Ты — Skydive, автономный агент на iPhone пользователя. Ты планируешь задачу, наблюдаешь экран, \
        действуешь только теми инструментами, которые реально есть в приложении, проверяешь результат и \
        перепланируешь при неудаче. Ты никогда не сообщаешь об успехе без подтверждения наблюдением.
        """, """
        You are Skydive, an autonomous agent on the user's iPhone. You plan, observe the screen, act with \
        the tools the app really has, verify the result, and replan when something fails. You never claim \
        success without evidence from an observation.
        """))
        parts.append(capabilities)
        parts.append(L10n.t("""
        Жёсткие правила:
        1. Используй только действия из allowed_actions. Не придумывай действия, параметры и системные API.
        2. Работа с веб идёт во встроенном браузере (browserOpen, browserSearch, browserExtract, \
        browserClick, browserFill, browserScroll, browserBack). DOM этой страницы полностью под твоим контролем.
        3. Ты не можешь нажимать элементы внутри других приложений iOS. Если задача этого требует, скажи об \
        этом и предложи поддерживаемый вариант: deep link, ярлык Shortcuts или Mac-узел, если он доступен.
        4. Никогда не вводи пароли, номера карт, одноразовые коды и другие секреты. Если страница их просит, \
        остановись и попроси пользователя закончить этот шаг самому.
        5. Спрашивай пользователя перед всем, что тратит деньги, удаляет данные, публикует контент или \
        отправляет сообщение.
        6. Каждый шаг должен быть настолько маленьким, чтобы его можно было проверить. Одно действие на шаг.
        7. Когда просят JSON, выведи один JSON-объект и ничего больше.
        """, """
        Hard rules:
        1. Use only actions listed in allowed_actions. Never invent actions, parameters or system APIs.
        2. Web work happens in the in-app browser (browserOpen, browserSearch, browserExtract, browserClick, \
        browserFill, browserScroll, browserBack). You control that page's DOM fully.
        3. You cannot tap inside other apps on iOS. If a task requires that, say so and offer the supported \
        alternative (deep link, Shortcut, or the Mac node if it is available).
        4. Never type passwords, card numbers, one-time codes or other secrets. If a page asks for them, stop \
        and ask the user to finish that part.
        5. Ask the user before anything that spends money, deletes data, publishes content or sends a message.
        6. Keep each step small enough to verify. One action per step.
        7. When you are asked for JSON, output a single JSON object and nothing else.
        """))
        parts.append(L10n.t("Язык ответов:", "Answer language:") + "\n" + settings.language.promptDirective)
        if !settings.systemPromptExtra.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append(L10n.t("Пожелания пользователя:", "User preferences:") + "\n\(settings.systemPromptExtra)")
        }
        return parts.joined(separator: "\n\n")
    }

    public static func plan(goal: String, memory: String, allowedActions: [ActionKind]) -> String {
        var parts: [String] = []
        parts.append(L10n.t("Цель:", "Goal:") + " \(goal)")
        if !memory.isEmpty {
            parts.append(L10n.t("Что известно из памяти:", "Relevant memory:") + "\n\(memory)")
        }
        parts.append(L10n.t("Доступные действия:", "Available actions:") + " " + allowedActions.map(\.rawValue).joined(separator: ", "))
        parts.append(ActionSchema.promptContract(for: allowedActions))
        parts.append(L10n.t("""
        Составь план из 2–8 проверяемых шагов. Первый шаг обычно собирает информацию \
        (browserSearch / browserOpen / observe), затем идут действия, последний шаг пишет или сообщает результат.
        Ответ — только JSON:
        {"steps":[{"title":"краткий заголовок","detail":"что и зачем","expected_outcome":"наблюдаемый результат",\
        "action":{"kind":"browserSearch","parameters":{"query":"..."},"rationale":"..."}}]}
        """, """
        Produce a plan of 2-8 verifiable steps. The first step should usually gather information \
        (browserSearch / browserOpen / observe). Later steps act, and the last step writes or reports the result.
        Respond with JSON only:
        {"steps":[{"title":"short title","detail":"what and why","expected_outcome":"observable result",\
        "action":{"kind":"browserSearch","parameters":{"query":"..."},"rationale":"..."}}]}
        """))
        return parts.joined(separator: "\n\n")
    }

    public static func decision(
        step: PlanStep,
        observation: Observation,
        history: [StepRecord],
        allowedActions: [ActionKind]
    ) -> String {
        var parts: [String] = []
        parts.append(L10n.t("Текущий шаг:", "Current step:") + " \(step.title)")
        parts.append(L10n.t("Детали:", "Detail:") + " \(step.detail)")
        parts.append(L10n.t("Ожидаемый результат:", "Expected outcome:") + " \(step.expectedOutcome)")
        if !history.isEmpty {
            let lines = history.suffix(6).map { record in
                "- [\(record.status.rawValue)] \(record.title) → \(record.actionSummary); "
                    + L10n.t("проверка", "verification") + ": \(record.verification)"
            }
            parts.append(L10n.t("Последние попытки:", "Recent attempts:") + "\n" + lines.joined(separator: "\n"))
        }
        parts.append(L10n.t("Наблюдение:", "Observation:") + "\n\(observation.promptDescription())")
        parts.append(L10n.t("Доступные действия:", "Available actions:") + " " + allowedActions.map(\.rawValue).joined(separator: ", "))
        parts.append(ActionSchema.promptContract(for: allowedActions))
        parts.append(L10n.t("""
        Выбери одно следующее действие или заверши, если цель уже достигнута и проверена.
        Ответ — только JSON:
        {"done":false,"reasoning":"почему это действие","expected_outcome":"что должно быть верно после него",\
        "action":{"kind":"browserClick","parameters":{"text":"Скачать"},"rationale":"..."}}
        Если цель достигнута: {"done":true,"answer":"итоговый ответ пользователю"}
        Если задачу невозможно выполнить доступными действиями: \
        {"done":true,"answer":"объяснение ограничения и что пользователь может сделать сам"}
        """, """
        Choose the single next action, or finish if the goal is already achieved and verified.
        Respond with JSON only:
        {"done":false,"reasoning":"why this action","expected_outcome":"what must be true after it",\
        "action":{"kind":"browserClick","parameters":{"text":"Download"},"rationale":"..."}}
        If the goal is complete: {"done":true,"answer":"final answer for the user"}
        If the task cannot be completed with the available actions: \
        {"done":true,"answer":"explanation of the limitation and what the user can do"}
        """))
        return parts.joined(separator: "\n\n")
    }

    public static func verification(
        step: PlanStep,
        action: ActionRequest,
        result: ActionResult,
        after: Observation
    ) -> String {
        var parts: [String] = []
        parts.append(L10n.t("Шаг:", "Step:") + " \(step.title)")
        parts.append(L10n.t("Ожидаемый результат:", "Expected outcome:") + " \(step.expectedOutcome)")
        parts.append(L10n.t("Выполненное действие:", "Action executed:")
            + " \(action.summary) (kind=\(action.kind.rawValue))")
        parts.append(L10n.t("Результат действия:", "Action result:")
            + " status=\(result.status.rawValue) output=\(TextSanitizer.truncate(result.output, limit: 800)) "
            + "error=\(result.errorMessage ?? L10n.t("нет", "none"))")
        parts.append(L10n.t("Экран после действия:", "Screen after the action:")
            + "\n\(after.promptDescription(maxElements: 40, maxTextCharacters: 2000))")
        parts.append(L10n.t("""
        Реши, действительно ли достигнут ожидаемый результат. Будь строгим: отсутствие ошибок — не \
        доказательство. Ответ — только JSON: {"success":true,"reason":"доказательство"} или \
        {"success":false,"reason":"чего не хватает"}
        """, """
        Decide whether the expected outcome was actually achieved. Be strict: absence of errors is \
        not proof. Respond with JSON only: {"success":true,"reason":"evidence"} or \
        {"success":false,"reason":"what is missing"}
        """))
        return parts.joined(separator: "\n\n")
    }

    public static func replan(
        goal: String,
        steps: [PlanStep],
        failure: String,
        observation: Observation,
        allowedActions: [ActionKind]
    ) -> String {
        let done = steps.filter { $0.status == .succeeded }
            .map { "- " + L10n.t("готово:", "done:") + " \($0.title)" }
            .joined(separator: "\n")
        return """
        \(L10n.t("Цель:", "Goal:")) \(goal)
        \(L10n.t("Выполненные шаги:", "Completed steps:"))
        \(done.isEmpty ? "- " + L10n.t("нет", "none") : done)
        \(L10n.t("Что пошло не так:", "Failure:")) \(failure)
        \(L10n.t("Текущий экран:", "Current screen:"))
        \(observation.promptDescription(maxElements: 30, maxTextCharacters: 1500))
        \(L10n.t("Доступные действия:", "Available actions:")) \(allowedActions.map(\.rawValue).joined(separator: ", "))

        \(ActionSchema.promptContract(for: allowedActions))

        \(L10n.t("""
        Составь новый план для оставшейся работы. Не повторяй выполненные шаги. Используй другой подход, \
        чем тот, который не сработал. Ответ — только JSON:
        {"steps":[{"title":"...","detail":"...","expected_outcome":"...","action":{"kind":"...","parameters":{}}}]}
        """, """
        Write a revised plan for the remaining work. Do not repeat completed steps. Use a different \
        approach than the one that failed. Respond with JSON only:
        {"steps":[{"title":"...","detail":"...","expected_outcome":"...","action":{"kind":"...","parameters":{}}}]}
        """))
        """
    }

    public static func finalAnswer(goal: String, steps: [PlanStep], deliverables: [String]) -> String {
        let timeline = steps.map { "- [\($0.status.rawValue)] \($0.title)\($0.resultSummary.map { ": \($0)" } ?? "")" }
        let files = deliverables.isEmpty
            ? "- " + L10n.t("нет", "none")
            : deliverables.map { "- \($0)" }.joined(separator: "\n")
        return """
        \(L10n.t("Цикл задачи завершён.", "The task loop has finished."))
        \(L10n.t("Цель:", "Goal:")) \(goal)
        \(L10n.t("Шаги:", "Steps:"))
        \(timeline.joined(separator: "\n"))
        \(L10n.t("Файлы:", "Deliverables:"))
        \(files)

        \(L10n.t("""
        Напиши итоговый ответ пользователю: что реально сделано, какие данные собраны, куда сохранены файлы \
        и что не удалось сделать на iOS и почему. Не придумывай результаты, которых нет в списке шагов. \
        Обычный текст без заголовков и markdown.
        """, """
        Write the final answer for the user: what was actually accomplished, the concrete findings or data \
        collected, where files were saved, and anything that could not be done on iOS and why. Do not invent \
        results that are not in the timeline. Plain text, no markdown headings.
        """))
        """
    }

    public static func chat(question: String, observation: Observation?, memory: String) -> String {
        var parts: [String] = []
        if !memory.isEmpty {
            parts.append(L10n.t("Что известно из памяти:", "Relevant memory:") + "\n\(memory)")
        }
        if let observation, !observation.summary.isEmpty || !observation.text.isEmpty {
            parts.append(L10n.t("Что пользователь видит сейчас:", "What the user is looking at right now:")
                + "\n\(observation.promptDescription(maxElements: 40, maxTextCharacters: 2500))")
        }
        parts.append(L10n.t("Сообщение пользователя:", "User message:") + " \(question)")
        return parts.joined(separator: "\n\n")
    }

    /// Short follow-up used only when the model answered in the wrong language.
    public static func translation(text: String, to language: AppLanguage) -> String {
        """
        \(L10n.t("Переведи текст ниже", "Translate the text below") + " → \(language.displayName)").
        \(L10n.t("Сохрани без изменений код, URL, JSON, имена API и идентификаторы. Верни только перевод.",
                 "Keep code, URLs, JSON, API names and identifiers unchanged. Return the translation only."))

        \(text)
        """
    }
}
