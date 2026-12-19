import Foundation
import SwiftUI
import UIKit
import SkydiveCore
import SkydiveVision

@MainActor
final class AppEnvironment: ObservableObject {
    static let shared = AppEnvironment()

    let storage: FileManagerStorage
    let settingsStore: SettingsStore
    let keychain = KeychainStore()
    let memory: MemoryStore
    let history: TaskHistoryStore
    let diagnostics: DiagnosticsLog
    let logger: DiagnosticsLogger
    let browser = BrowserController()
    let screen = ScreenCaptureService()
    let speech = SpeechService()
    let automation = BackgroundAutomation()
    let timings = TimingCollector()

    @Published var settings: AgentSettings
    @Published var capabilities: [CapabilityDescriptor] = []
    @Published var models: [LLMModelDescriptor] = []
    @Published var isLoadingModels = false
    @Published var modelError: String?
    @Published var hasAPIKey = false
    @Published var externalNodeReachable = false
    @Published var externalNodeStatus = L10n.t("Ещё не проверялся", "Not checked yet")
    @Published var lastObservation: Observation?
    @Published var queuedGoals: [String] = BackgroundAutomation.queuedGoals
    @Published var pendingUserQuestion: String?

    lazy var executor: AppActionExecutor = AppActionExecutor(environment: self)
    lazy var coordinator: AgentCoordinator = AgentCoordinator(environment: self)

    private var userAnswerContinuation: CheckedContinuation<String?, Never>?

    init() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let storage = FileManagerStorage(root: documents)
        let settingsStore = SettingsStore(store: UserDefaultsKeyValueStore())
        self.storage = storage
        self.settingsStore = settingsStore
        self.settings = settingsStore.settings
        self.memory = MemoryStore(storage: storage)
        self.history = TaskHistoryStore(storage: storage)
        self.diagnostics = DiagnosticsLog(storage: storage)
        self.logger = DiagnosticsLogger(diagnostics: diagnostics)
        L10n.language = settingsStore.settings.language
        refreshAPIKeyState()
        refreshCapabilities()
        automation.onRefresh = { [weak self] in
            await self?.runQueuedTasksInBackground()
        }
    }

    func bootstrap() {
        Task {
            await speech.refreshAuthorizationStatus()
            refreshCapabilities()
            await refreshModels()
            await checkExternalNode()
        }
    }

    // MARK: - Settings

    func saveSettings(_ transform: (inout AgentSettings) -> Void) {
        settingsStore.update(transform)
        settings = settingsStore.settings
        L10n.language = settings.language
        refreshCapabilities()
    }

    func replaceSettings(_ newValue: AgentSettings) {
        settingsStore.replace(newValue)
        settings = settingsStore.settings
        L10n.language = settings.language
        refreshCapabilities()
    }

    func resetSettings() {
        replaceSettings(.default)
        refreshAPIKeyState()
    }

    // MARK: - Keys

    func apiKey(for provider: LLMProviderID) -> String {
        keychain.read(account: provider.keychainAccount) ?? ""
    }

    func saveAPIKey(_ value: String, for provider: LLMProviderID) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            keychain.delete(account: provider.keychainAccount)
        } else {
            try keychain.save(trimmed, account: provider.keychainAccount)
        }
        refreshAPIKeyState()
        Task { await refreshModels() }
    }

    func deleteAPIKey(for provider: LLMProviderID) {
        keychain.delete(account: provider.keychainAccount)
        refreshAPIKeyState()
        models = ModelCatalog.curated(for: settings.provider)
    }

    func refreshAPIKeyState() {
        hasAPIKey = keychain.hasKey(account: settings.provider.keychainAccount)
    }

    func makeClient() throws -> LLMClient {
        try LLMClientFactory.make(settings: settings, apiKey: apiKey(for: settings.provider))
    }

    // MARK: - Models

    func refreshModels() async {
        guard !isLoadingModels else { return }
        isLoadingModels = true
        modelError = nil
        defer { isLoadingModels = false }
        do {
            let client = try makeClient()
            let fetched = try await client.listModels()
            models = ModelCatalog.merge(fetched: fetched, provider: settings.provider)
            await diagnostics.append(.info, L10n.t("Загружено \(fetched.count) моделей от \(settings.provider.displayName)", "Loaded \(fetched.count) models from \(settings.provider.displayName)"))
        } catch {
            models = ModelCatalog.curated(for: settings.provider)
            modelError = error.localizedDescription
            await diagnostics.append(.warning, L10n.t("Список моделей недоступен: ", "Model list unavailable: ") + error.localizedDescription)
        }
    }

    // MARK: - Capabilities

    func capabilitySnapshot() -> DeviceCapabilitySnapshot {
        var snapshot = DeviceCapabilitySnapshot.inAppOnly
        if screen.isAvailable {
            snapshot.screenCapture = screen.isFresh ? .available : .needsPermission(screen.statusDescription)
        } else {
            snapshot.screenCapture = .unavailable(screen.statusDescription)
        }
        snapshot.ocr = .available
        snapshot.speechInput = (speech.speechAuthorized && speech.microphoneAuthorized)
            ? .available
            : .needsPermission(L10n.t("Разрешите микрофон и распознавание речи на экране «Доступы»", "Allow microphone and speech recognition on the Permissions screen"))
        snapshot.speechOutput = .available
        snapshot.deepLinks = .available
        snapshot.shortcuts = UIApplication.shared.canOpenURL(URL(string: "shortcuts://")!)
            ? .available
            : .unavailable(L10n.t("Приложение «Команды» не установлено", "The Shortcuts app is not installed"))
        snapshot.fileSystem = .available
        snapshot.clipboard = .available
        if settings.externalNodeEnabled {
            snapshot.externalNode = externalNodeReachable
                ? .available
                : .needsPermission(L10n.t("Mac-узел недоступен по адресу ", "Mac node not reachable at ") + settings.externalNodeURL)
        } else {
            snapshot.externalNode = .unavailable(L10n.t("Отключено в настройках → Mac-узел", "Disabled in Settings → Mac node"))
        }
        snapshot.backgroundAutomation = settings.backgroundAutomationEnabled
            ? .available
            : .unavailable(L10n.t("Включите фоновые запуски на экране «Автоматизация»", "Enable background runs on the Automation screen"))
        return snapshot
    }

    func refreshCapabilities() {
        capabilities = CapabilityRegistry().descriptors(capabilitySnapshot())
    }

    func macNodeToken() -> String {
        keychain.read(account: "mac-node-token") ?? ""
    }

    func saveMacNodeToken(_ value: String) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            keychain.delete(account: "mac-node-token")
        } else {
            try keychain.save(trimmed, account: "mac-node-token")
        }
    }

    func checkExternalNode() async {
        guard settings.externalNodeEnabled, let url = URL(string: settings.externalNodeURL) else {
            externalNodeReachable = false
            externalNodeStatus = settings.externalNodeEnabled
                ? L10n.t("Некорректный адрес узла", "Invalid node URL")
                : L10n.t("Отключено", "Disabled")
            refreshCapabilities()
            return
        }
        let client = ExternalNodeClient(baseURL: url, token: macNodeToken())
        let healthy = await client.health()
        externalNodeReachable = healthy
        externalNodeStatus = healthy ? L10n.t("Подключено к ", "Connected to ") + url.absoluteString : L10n.t("Нет ответа от ", "No response from ") + url.absoluteString
        refreshCapabilities()
    }

    // MARK: - Observation

    func currentObservation(includeImage: Bool) async -> Observation {
        if screen.isFresh, let image = screen.latestImage() {
            let analyzer = ScreenAnalyzer(includeImageByDefault: includeImage)
            if let observation = try? await analyzer.analyze(image, includeImage: includeImage) {
                lastObservation = observation
                return observation
            }
        }
        if browser.hasPage, let page = try? await browser.extract() {
            let observation = BrowserPageParser.observation(from: page)
            lastObservation = observation
            return observation
        }
        let empty = Observation(
            source: .none,
            summary: L10n.t("Агенту сейчас ничего не видно.", "Nothing is visible to the agent right now."),
            context: screen.statusDescription
        )
        lastObservation = empty
        return empty
    }

    /// Races the screen analysis against a deadline. Used by the chat path: a slow OCR pass must
    /// not delay the first token, and a missing observation is better than a late one.
    func observationIfReady(within seconds: Double) async -> Observation? {
        await withTaskGroup(of: Observation?.self) { group in
            group.addTask { [weak self] in
                guard let self else { return nil }
                return await self.currentObservation(includeImage: false)
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(max(seconds, 0.1) * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    // MARK: - Actions

    func perform(_ rawAction: ActionRequest) async -> ActionResult {
        let started = Date()
        func elapsed() -> Int { Int(Date().timeIntervalSince(started) * 1000) }

        // The planner already normalizes, but actions can also arrive from intents and the headless
        // queue, so the executor repeats it with the last observation's element ids available.
        let action = ActionNormalizer.normalize(rawAction, elements: lastObservation?.elements ?? [])

        if let validation = action.validationError() {
            return ActionResult(status: .failed, errorMessage: validation, durationMilliseconds: elapsed(), performedBy: action.kind.rawValue)
        }

        do {
            switch action.kind {
            case .browserOpen:
                guard let raw = action.parameter(ActionParameters.url), let url = URL(string: raw) else {
                    return ActionResult(status: .failed, errorMessage: L10n.t("Некорректный URL", "Invalid URL"), performedBy: "in-app browser")
                }
                let ok = await browser.load(url)
                let observation = await currentObservation(includeImage: false)
                return ActionResult(
                    status: ok ? .succeeded : .failed,
                    output: ok ? L10n.t("Открыл «\(browser.pageTitle)» (\(browser.currentURL))", "Opened “\(browser.pageTitle)” (\(browser.currentURL))") : "",
                    errorMessage: ok ? nil : (browser.lastError ?? L10n.t("Страница не загрузилась", "The page did not load")),
                    durationMilliseconds: elapsed(),
                    observation: observation,
                    performedBy: "in-app browser"
                )

            case .browserSearch:
                guard let query = action.parameter(ActionParameters.query) else {
                    return ActionResult(status: .failed, errorMessage: L10n.t("Не указан поисковый запрос", "Missing query"), performedBy: "in-app browser")
                }
                let ok = await browser.search(query, engine: settings.searchEngine)
                let observation = await currentObservation(includeImage: false)
                return ActionResult(
                    status: ok ? .succeeded : .failed,
                    output: ok ? L10n.t("Результаты поиска «\(query)» загружены: \(browser.currentURL)", "Search results for “\(query)” loaded from \(browser.currentURL)") : "",
                    errorMessage: ok ? nil : (browser.lastError ?? L10n.t("Поиск не удался", "Search failed")),
                    durationMilliseconds: elapsed(),
                    observation: observation,
                    performedBy: "in-app browser"
                )

            case .browserExtract:
                let page = try await browser.extract()
                let observation = BrowserPageParser.observation(from: page)
                lastObservation = observation
                let excerpt = TextSanitizer.truncate(page.text, limit: 2500)
                return ActionResult(
                    status: .succeeded,
                    output: "\(page.title)\n\(page.url)\n\n\(excerpt)",
                    durationMilliseconds: elapsed(),
                    observation: observation,
                    performedBy: "in-app browser"
                )

            case .browserClick:
                let selector = action.parameter(ActionParameters.selector)
                let text = action.parameter(ActionParameters.text)
                guard selector != nil || text != nil else {
                    let missingID = action.parameter(ActionParameters.elementID)
                    return ActionResult(
                        status: .failed,
                        errorMessage: missingID.map {
                            L10n.t("элемент с id «\($0)» не найден на текущем экране",
                                   "no element with id “\($0)” on the current screen")
                        } ?? L10n.t("нужен один из параметров: text, selector или element_id",
                                     "one of text, selector or element_id is required"),
                        performedBy: "in-app browser"
                    )
                }
                var outcome: (Bool, String)
                if let selector {
                    outcome = try await browser.click(selector: selector)
                    if !outcome.0, let text {
                        outcome = try await browser.click(text: text)
                    }
                } else if let text {
                    outcome = try await browser.click(text: text)
                } else {
                    outcome = (false, L10n.t("не удалось определить элемент", "could not resolve the element"))
                }
                let observation = await currentObservation(includeImage: false)
                return ActionResult(
                    status: outcome.0 ? .succeeded : .failed,
                    output: outcome.0 ? L10n.t("Нажал «\(outcome.1)»", "Clicked “\(outcome.1)”") : "",
                    errorMessage: outcome.0 ? nil : outcome.1,
                    durationMilliseconds: elapsed(),
                    observation: observation,
                    performedBy: "in-app browser"
                )

            case .browserFill:
                guard let value = action.parameter(ActionParameters.value) else {
                    return ActionResult(
                        status: .failed,
                        errorMessage: L10n.t("нет параметра «value»", "missing parameter “value”"),
                        performedBy: "in-app browser"
                    )
                }
                let selector = action.parameter(ActionParameters.selector)
                let field = action.parameter(ActionParameters.fieldLabel)
                guard selector != nil || field != nil else {
                    let missingID = action.parameter(ActionParameters.elementID)
                    return ActionResult(
                        status: .failed,
                        errorMessage: missingID.map {
                            L10n.t("поле с id «\($0)» не найдено на текущем экране",
                                   "no field with id “\($0)” on the current screen")
                        } ?? L10n.t("нужен один из параметров: field, selector или element_id",
                                     "one of field, selector or element_id is required"),
                        performedBy: "in-app browser"
                    )
                }
                var outcome: (Bool, String)
                if let selector {
                    outcome = try await browser.fill(selector: selector, value: value)
                    if !outcome.0, let field {
                        outcome = try await browser.fill(field: field, value: value)
                    }
                } else if let field {
                    outcome = try await browser.fill(field: field, value: value)
                } else {
                    outcome = (false, L10n.t("поле не найдено", "field not found"))
                }
                let target = field ?? selector ?? ""
                return ActionResult(
                    status: outcome.0 ? .succeeded : .failed,
                    output: outcome.0 ? L10n.t("Заполнил «\(target)»", "Filled “\(target)”") : "",
                    errorMessage: outcome.0 ? nil : outcome.1,
                    durationMilliseconds: elapsed(),
                    performedBy: "in-app browser"
                )

            case .browserScroll:
                let direction = action.parameter(ActionParameters.direction) ?? "down"
                let (ok, message) = try await browser.scroll(direction: direction)
                let observation = await currentObservation(includeImage: false)
                return ActionResult(
                    status: ok ? .succeeded : .failed,
                    output: ok ? L10n.t("Прокрутил \(direction) (\(message))", "Scrolled \(direction) (\(message))") : "",
                    errorMessage: ok ? nil : message,
                    durationMilliseconds: elapsed(),
                    observation: observation,
                    performedBy: "in-app browser"
                )

            case .browserBack:
                let ok = await browser.back()
                let observation = await currentObservation(includeImage: false)
                return ActionResult(
                    status: ok ? .succeeded : .failed,
                    output: ok ? L10n.t("Вернулся на \(browser.currentURL)", "Went back to \(browser.currentURL)") : "",
                    errorMessage: ok ? nil : L10n.t("В браузере агента нет предыдущей страницы", "There is no previous page in the agent browser"),
                    durationMilliseconds: elapsed(),
                    observation: observation,
                    performedBy: "in-app browser"
                )

            case .openURL:
                guard let raw = action.parameter(ActionParameters.url), let url = URL(string: raw) else {
                    return ActionResult(status: .failed, errorMessage: L10n.t("Некорректный URL", "Invalid URL"), performedBy: "system")
                }
                let opened = await UIApplication.shared.open(url, options: [:])
                return ActionResult(
                    status: opened ? .succeeded : .failed,
                    output: opened ? L10n.t("iOS открыла \(raw)", "iOS opened \(raw)") : "",
                    errorMessage: opened ? nil : L10n.t("iOS отказалась открывать \(raw)", "iOS refused to open \(raw)"),
                    durationMilliseconds: elapsed(),
                    performedBy: "system"
                )

            case .openApp:
                let requested = action.parameter(ActionParameters.appName) ?? ""
                let scheme = action.parameter(ActionParameters.scheme) ?? AppCatalog.scheme(for: requested)
                guard let scheme, let url = AppCatalog.url(for: scheme) ?? URL(string: "\(scheme)://") else {
                    return ActionResult(
                        status: .failed,
                        errorMessage: "No known URL scheme for “\(requested)”. Create a Shortcut for this app and let the agent run it instead.",
                        durationMilliseconds: elapsed(),
                        performedBy: "system"
                    )
                }
                guard UIApplication.shared.canOpenURL(url) else {
                    return ActionResult(
                        status: .failed,
                        errorMessage: "iOS says \(scheme):// cannot be opened on this device.",
                        durationMilliseconds: elapsed(),
                        performedBy: "system"
                    )
                }
                let opened = await UIApplication.shared.open(url, options: [:])
                return ActionResult(
                    status: opened ? .succeeded : .failed,
                    output: opened ? L10n.t("Открыл \(scheme)://", "Opened \(scheme)://") : "",
                    errorMessage: opened ? nil : L10n.t("iOS отказалась открывать \(scheme)://", "iOS refused to open \(scheme)://"),
                    durationMilliseconds: elapsed(),
                    performedBy: "system"
                )

            case .runShortcut:
                guard let name = action.parameter(ActionParameters.shortcutName) else {
                    return ActionResult(status: .failed, errorMessage: L10n.t("Не указано имя ярлыка", "Missing shortcut name"), performedBy: "shortcuts")
                }
                guard let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                      let url = URL(string: "shortcuts://run-shortcut?name=\(encoded)") else {
                    return ActionResult(status: .failed, errorMessage: L10n.t("Некорректное имя ярлыка", "Invalid shortcut name"), performedBy: "shortcuts")
                }
                let opened = await UIApplication.shared.open(url, options: [:])
                return ActionResult(
                    status: opened ? .succeeded : .failed,
                    output: opened ? L10n.t("Попросил «Команды» запустить «\(name)»", "Asked Shortcuts to run “\(name)”") : "",
                    errorMessage: opened ? nil : L10n.t("«Команды» отказались открыть ярлык", "Shortcuts refused to open the shortcut"),
                    durationMilliseconds: elapsed(),
                    performedBy: "shortcuts"
                )

            case .speak:
                let text = action.parameter(ActionParameters.text) ?? action.parameter(ActionParameters.message) ?? ""
                speech.speak(text, rate: settings.speechRate)
                return ActionResult(status: .succeeded, output: L10n.t("Произнесено вслух", "Spoken aloud"), durationMilliseconds: elapsed(), performedBy: "speech")

            case .writeFile:
                guard let path = action.parameter(ActionParameters.path), let content = action.parameter(ActionParameters.content) else {
                    return ActionResult(status: .failed, errorMessage: L10n.t("Не указан путь или содержимое", "Missing path or content"), performedBy: "files")
                }
                try storage.write(Data(content.utf8), to: path)
                let url = storage.url(for: path)
                return ActionResult(
                    status: .succeeded,
                    output: L10n.t("Сохранил \(content.count) символов в \(url.lastPathComponent)", "Saved \(content.count) characters to \(url.lastPathComponent)"),
                    durationMilliseconds: elapsed(),
                    performedBy: "files"
                )

            case .copyToClipboard:
                let text = action.parameter(ActionParameters.content) ?? action.parameter(ActionParameters.text) ?? ""
                UIPasteboard.general.string = text
                return ActionResult(status: .succeeded, output: L10n.t("Скопировал \(text.count) символов", "Copied \(text.count) characters"), durationMilliseconds: elapsed(), performedBy: "clipboard")

            case .askUser:
                let message = action.parameter(ActionParameters.message) ?? L10n.t("Агенту нужен ваш ответ.", "The agent needs your input.")
                let answer = await askUser(message)
                return ActionResult(
                    status: answer == nil ? .cancelled : .succeeded,
                    output: answer ?? "",
                    errorMessage: answer == nil ? L10n.t("Пользователь не ответил", "The user did not answer") : nil,
                    durationMilliseconds: elapsed(),
                    performedBy: "user"
                )

            case .externalLaunchApp:
                guard let client = externalClient() else {
                    return ActionResult(status: .failed, errorMessage: L10n.t("Mac-узел отключён или настроен неверно", "Mac node is disabled or misconfigured"), performedBy: "mac-node")
                }
                let bundleID = action.parameter(ActionParameters.bundleID) ?? settings.externalBundleID
                try await client.launch(bundleID: bundleID)
                return ActionResult(status: .succeeded, output: L10n.t("Mac-узел запустил \(bundleID)", "Mac node launched \(bundleID)"), durationMilliseconds: elapsed(), performedBy: "mac-node")

            case .externalTap:
                guard let client = externalClient() else {
                    return ActionResult(status: .failed, errorMessage: L10n.t("Mac-узел отключён или настроен неверно", "Mac node is disabled or misconfigured"), performedBy: "mac-node")
                }
                guard let point = screenPoint(for: action) else {
                    return ActionResult(status: .failed, errorMessage: L10n.t("Не удалось определить положение элемента на экране", "Could not resolve a screen position for that element"), performedBy: "mac-node")
                }
                try await client.tap(x: Double(point.x), y: Double(point.y))
                return ActionResult(status: .succeeded, output: L10n.t("Mac-узел нажал (\(Int(point.x)), \(Int(point.y)))", "Mac node tapped (\(Int(point.x)), \(Int(point.y)))"), durationMilliseconds: elapsed(), performedBy: "mac-node")

            case .externalType:
                guard let client = externalClient() else {
                    return ActionResult(status: .failed, errorMessage: L10n.t("Mac-узел отключён или настроен неверно", "Mac node is disabled or misconfigured"), performedBy: "mac-node")
                }
                guard let text = action.parameter(ActionParameters.text) else {
                    return ActionResult(status: .failed, errorMessage: L10n.t("Не указан текст", "Missing text"), performedBy: "mac-node")
                }
                try await client.type(text: text)
                return ActionResult(status: .succeeded, output: L10n.t("Mac-узел ввёл \(text.count) символов", "Mac node typed \(text.count) characters"), durationMilliseconds: elapsed(), performedBy: "mac-node")

            case .externalSwipe:
                guard let client = externalClient() else {
                    return ActionResult(status: .failed, errorMessage: L10n.t("Mac-узел отключён или настроен неверно", "Mac node is disabled or misconfigured"), performedBy: "mac-node")
                }
                try await client.swipe(direction: action.parameter(ActionParameters.direction) ?? "up")
                return ActionResult(status: .succeeded, output: L10n.t("Mac-узел выполнил свайп", "Mac node swiped"), durationMilliseconds: elapsed(), performedBy: "mac-node")

            case .observe:
                let observation = await currentObservation(includeImage: settings.sendScreenImages)
                return ActionResult(
                    status: .succeeded,
                    output: observation.summary,
                    durationMilliseconds: elapsed(),
                    observation: observation,
                    performedBy: "vision"
                )

            case .finish:
                let text = action.parameter(ActionParameters.message) ?? action.parameter("answer") ?? L10n.t("Задача завершена.", "Task finished.")
                return ActionResult(status: .succeeded, output: text, durationMilliseconds: elapsed(), performedBy: "agent")
            }
        } catch {
            return ActionResult(
                status: .failed,
                errorMessage: error.localizedDescription,
                durationMilliseconds: elapsed(),
                performedBy: action.kind.rawValue
            )
        }
    }

    private func externalClient() -> ExternalNodeClient? {
        guard settings.externalNodeEnabled, let url = URL(string: settings.externalNodeURL) else { return nil }
        return ExternalNodeClient(baseURL: url, token: macNodeToken())
    }

    private func screenPoint(for action: ActionRequest) -> CGPoint? {
        let bounds = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.screen.bounds }
            .first ?? CGRect(x: 0, y: 0, width: 430, height: 932)
        if let rawX = action.parameter("x"), let rawY = action.parameter("y"),
           let x = Double(rawX), let y = Double(rawY) {
            return CGPoint(x: x * bounds.width, y: y * bounds.height)
        }
        guard let observation = lastObservation else { return nil }
        let identifier = action.parameter(ActionParameters.elementID)
        let label = action.parameter(ActionParameters.elementLabel) ?? action.parameter(ActionParameters.text)
        let element = observation.elements.first { $0.id == identifier }
            ?? observation.elements.first { element in
                guard let label else { return false }
                return element.label.lowercased().contains(label.lowercased())
            }
        guard let element else { return nil }
        return CGPoint(x: element.frame.centerX * bounds.width, y: element.frame.centerY * bounds.height)
    }

    // MARK: - User questions

    func askUser(_ message: String) async -> String? {
        await withCheckedContinuation { continuation in
            userAnswerContinuation = continuation
            pendingUserQuestion = message
        }
    }

    func answerUserQuestion(_ text: String?) {
        pendingUserQuestion = nil
        userAnswerContinuation?.resume(returning: text)
        userAnswerContinuation = nil
    }

    // MARK: - Task records

    func recordOutcome(_ outcome: TaskOutcome, goal: String, startedAt: Date) async {
        let record = TaskRecord(
            id: UUID().uuidString,
            goal: goal,
            status: outcome.status,
            summary: outcome.summary,
            startedAt: startedAt,
            finishedAt: Date(),
            steps: outcome.steps,
            deliverables: outcome.deliverables
        )
        _ = try? await history.add(record)
        if outcome.status == .completed {
            _ = try? await memory.add(
                text: "Task “\(goal)” finished. Result: \(TextSanitizer.truncate(outcome.summary, limit: 600))",
                kind: .taskSummary,
                tags: ["task"],
                importance: 0.4
            )
        }
        await diagnostics.append(.info, L10n.t("задача \(outcome.status.rawValue): ", "task \(outcome.status.rawValue): ") + TextSanitizer.truncate(goal, limit: 120))
    }

    // MARK: - Headless runs

    func runHeadless(goal: String) async -> TaskOutcome {
        let startedAt = Date()
        let client: LLMClient
        do {
            client = try makeClient()
        } catch {
            return TaskOutcome(status: .failed, summary: error.localizedDescription, errorMessage: error.localizedDescription)
        }
        let snapshot = capabilitySnapshot()
        let registry = CapabilityRegistry()
        let systemPrompt = PromptBuilder.system(settings: settings, capabilities: registry.promptSummary(snapshot))
        let planner = LLMAgentPlanner(client: client, settings: settings, systemPrompt: systemPrompt)
        let engine = TaskEngine(
            planner: planner,
            executor: executor,
            policy: SecurityPolicy(allowExternalNode: settings.externalNodeEnabled, autoApproveLowRisk: false),
            confirmer: DenyAllConfirmer(),
            logger: logger,
            config: TaskEngine.Configuration(maxSteps: settings.maxSteps, maxReplans: settings.maxReplans),
            emit: { _ in }
        )
        let memoryContext = await memory.contextBlock(query: goal)
        let outcome = await engine.run(
            task: AgentTask(goal: goal, allowScreenImages: settings.sendScreenImages),
            memory: memoryContext
        )
        await recordOutcome(outcome, goal: goal, startedAt: startedAt)
        return outcome
    }

    func runQueuedTasksInBackground() async {
        let goals = BackgroundAutomation.queuedGoals
        guard !goals.isEmpty else { return }
        var remaining = goals
        for goal in goals {
            let outcome = await runHeadless(goal: goal)
            BackgroundAutomation.postNotification(
                title: outcome.status == .completed ? L10n.t("Skydive выполнил фоновую задачу", "Skydive finished a background task") : L10n.t("Skydive остановил фоновую задачу", "Skydive stopped a background task"),
                body: TextSanitizer.truncate(outcome.summary, limit: 180)
            )
            remaining.removeAll { $0 == goal }
            BackgroundAutomation.setQueuedGoals(remaining)
            queuedGoals = remaining
            if outcome.status == .cancelled { break }
        }
    }

    func enqueueGoal(_ goal: String) {
        let trimmed = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var goals = BackgroundAutomation.queuedGoals
        goals.append(trimmed)
        BackgroundAutomation.setQueuedGoals(goals)
        queuedGoals = goals
    }

    func removeQueuedGoal(at index: Int) {
        var goals = BackgroundAutomation.queuedGoals
        guard goals.indices.contains(index) else { return }
        goals.remove(at: index)
        BackgroundAutomation.setQueuedGoals(goals)
        queuedGoals = goals
    }
}

/// Thin adapter that lets the core engine call into the app's services.
final class AppActionExecutor: ActionExecuting, @unchecked Sendable {
    private let environment: AppEnvironment

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    func observe(_ request: ObservationRequest) async throws -> Observation {
        await environment.currentObservation(includeImage: request.includeImage)
    }

    func perform(_ action: ActionRequest) async throws -> ActionResult {
        await environment.perform(action)
    }

    func capabilitySnapshot() async -> DeviceCapabilitySnapshot {
        await environment.capabilitySnapshot()
    }
}
