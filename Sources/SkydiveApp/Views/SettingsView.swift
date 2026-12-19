import SwiftUI
import SkydiveCore

struct SettingsView: View {
    @EnvironmentObject private var environment: AppEnvironment

    @State private var nodeToken = ""
    @State private var nodeTokenStatus = ""

    var body: some View {
        Form {
            Section {
                Picker(L10n.t("Язык интерфейса и ответов", "Interface and answer language"), selection: bind(\.language)) {
                    ForEach(AppLanguage.allCases, id: \.self) { language in
                        Text(language.displayName).tag(language)
                    }
                }
                Toggle(L10n.t("Переводить ответы на русский", "Translate answers automatically"), isOn: bind(\.autoTranslateAnswers))
            } header: {
                Text(L10n.t("Язык", "Language"))
            } footer: {
                Text(L10n.t("Модель получает указание отвечать на выбранном языке. Если провайдер всё равно вернул английский текст, Skydive переведёт его отдельным коротким запросом.", "The model is instructed to answer in the chosen language. If the provider still answers in English, Skydive translates it with one short follow-up request."))
            }

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(L10n.t("Температура", "Temperature"))
                        Spacer()
                        Text(String(format: "%.2f", environment.settings.temperature))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Palette.textSecondary)
                    }
                    Slider(value: bind(\.temperature), in: 0...1.2, step: 0.05)
                        .tint(Palette.accent)
                }
                Stepper(
                    L10n.t("Максимум токенов в ответе: \(environment.settings.maxTokens)", "Max output tokens: \(environment.settings.maxTokens)"),
                    value: bind(\.maxTokens), in: 256...8000, step: 256
                )
                Stepper(
                    L10n.t("Максимум действий в задаче: \(environment.settings.maxSteps)", "Max actions per task: \(environment.settings.maxSteps)"),
                    value: bind(\.maxSteps), in: 1...60
                )
                Stepper(
                    L10n.t("Максимум перепланирований: \(environment.settings.maxReplans)", "Max replans: \(environment.settings.maxReplans)"),
                    value: bind(\.maxReplans), in: 0...8
                )
            } header: {
                Text(L10n.t("Поведение модели", "Model behaviour"))
            } footer: {
                Text(L10n.t("Низкая температура делает план предсказуемым. Лимит действий останавливает зацикленный цикл.", "Lower temperature keeps plans predictable. The action limit stops a runaway loop."))
            }

            Section {
                Toggle(L10n.t("Отправлять кадры экрана модели", "Send screen frames to the model"), isOn: bind(\.sendScreenImages))
                Toggle(L10n.t("Автоподтверждение безопасных действий", "Auto-approve low-risk actions"), isOn: bind(\.autoApproveLowRisk))
            } header: {
                Text(L10n.t("Безопасность", "Safety"))
            } footer: {
                Text(L10n.t("Кадры экрана уходят только при включённом переключателе и только вашему провайдеру. Поля паролей вырезаются до отправки. Ярлыки, запуск других приложений и Mac-узел всегда требуют подтверждения.", "Screen frames are only sent when this is on, and only to your configured provider. Sensitive fields such as passwords are stripped before anything leaves the device. Confirmation is always required for shortcuts, opening other apps and the Mac node."))
            }

            Section {
                Toggle(L10n.t("Озвучивать ответы", "Speak answers aloud"), isOn: bind(\.speakAnswers))
                HStack {
                    Text(L10n.t("Скорость речи", "Speech rate"))
                    Slider(value: bind(\.speechRate), in: 0.35...0.6)
                        .tint(Palette.accentSecondary)
                }
            } header: {
                Text(L10n.t("Голос", "Voice"))
            }

            Section {
                Picker(L10n.t("Поисковик", "Search engine"), selection: bind(\.searchEngine)) {
                    ForEach(AgentSettings.SearchEngine.allCases, id: \.self) { engine in
                        Text(engine.displayName).tag(engine)
                    }
                }
            } header: {
                Text(L10n.t("Веб", "Web"))
            } footer: {
                Text(L10n.t("Поиск идёт во встроенном браузере, поэтому агент может читать и нажимать результаты.", "Search runs in the in-app browser, so the agent can read and click the results page."))
            }

            Section {
                Toggle(L10n.t("Включить Mac-узел", "Enable Mac node"), isOn: bind(\.externalNodeEnabled))
                TextField("http://192.168.1.10:8100", text: bind(\.externalNodeURL))
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField(L10n.t("Bundle id по умолчанию (Safari)", "Default bundle id (Safari)"), text: bind(\.externalBundleID))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                HStack(spacing: 8) {
                    SecureField(L10n.t("Общий токен узла", "Shared node token"), text: $nodeToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button(L10n.t("Сохранить", "Save")) {
                        do {
                            try environment.saveMacNodeToken(nodeToken)
                            nodeToken = ""
                            nodeTokenStatus = L10n.t("Токен сохранён в Keychain", "Token stored in Keychain")
                        } catch {
                            nodeTokenStatus = error.localizedDescription
                        }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                if !nodeTokenStatus.isEmpty {
                    Text(nodeTokenStatus)
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
                HStack {
                    Button(L10n.t("Проверить связь", "Test connection")) {
                        Task { await environment.checkExternalNode() }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    Spacer()
                    Text(environment.externalNodeStatus)
                        .font(.caption)
                        .foregroundStyle(environment.externalNodeReachable ? Palette.success : Palette.textSecondary)
                        .multilineTextAlignment(.trailing)
                }
            } header: {
                Text(L10n.t("Mac-узел выполнения", "Mac execution node"))
            } footer: {
                Text(L10n.t("Узел — единственный способ отправлять реальные нажатия в другие приложения. Запустите mac-node/skydive_node.py на Mac с подключённым iPhone; каждое нажатие сначала подтверждается в приложении.", "The node is the only way to send real taps into other apps. Run mac-node/skydive_node.py on a Mac with the iPhone connected; every tap is confirmed in the app first."))
            }

            Section {
                TextEditor(text: bind(\.systemPromptExtra))
                    .frame(minHeight: 90)
                    .font(.system(size: 13))
            } header: {
                Text(L10n.t("Дополнительные инструкции", "Extra instructions"))
            } footer: {
                Text(L10n.t("Добавляются к системному промпту: тон, язык, предпочтения по темам.", "Appended to the system prompt. Use it for tone, language or domain preferences."))
            }

            Section {
                Button(L10n.t("Сбросить все настройки", "Reset all settings")) {
                    environment.resetSettings()
                }
                .foregroundStyle(Palette.danger)
            }
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle(L10n.t("Настройки агента", "Agent Settings"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func bind<T>(_ keyPath: WritableKeyPath<AgentSettings, T>) -> Binding<T> {
        Binding(
            get: { environment.settings[keyPath: keyPath] },
            set: { value in
                environment.saveSettings { $0[keyPath: keyPath] = value }
            }
        )
    }
}
