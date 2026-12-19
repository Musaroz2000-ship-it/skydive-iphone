import SwiftUI
import SkydiveCore

struct ModelsView: View {
    @EnvironmentObject private var environment: AppEnvironment

    @State private var keyInput = ""
    @State private var showKey = false
    @State private var search = ""
    @State private var statusMessage: String?

    private var filtered: [LLMModelDescriptor] {
        let models = environment.models.isEmpty
            ? ModelCatalog.curated(for: environment.settings.provider)
            : environment.models
        guard !search.isEmpty else { return models }
        return models.filter {
            $0.id.localizedCaseInsensitiveContains(search) || $0.name.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        Form {
            Section {
                Picker(L10n.t("Провайдер", "Provider"), selection: providerBinding) {
                    ForEach(LLMProviderID.allCases) { provider in
                        Text(provider.displayName).tag(provider)
                    }
                }
                if environment.settings.provider == .custom {
                    TextField(L10n.t("Базовый URL, например http://192.168.1.10:8080/v1", "Base URL, e.g. http://192.168.1.10:8080/v1"), text: baseURLBinding)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Label(
                    environment.hasAPIKey ? L10n.t("Ключ сохранён в Keychain iOS", "Key stored in the iOS Keychain") : L10n.t("Ключ не сохранён", "No key stored"),
                    systemImage: environment.hasAPIKey ? "checkmark.seal.fill" : "key"
                )
                .font(.footnote)
                .foregroundStyle(environment.hasAPIKey ? Palette.success : Palette.warning)
            } header: {
                Text(L10n.t("Провайдер", "Provider"))
            } footer: {
                Text(L10n.t("OpenRouter и NVIDIA NIM дают OpenAI-совместимые эндпоинты. «Свой сервер» позволяет указать локальный llama.cpp или Ollama.", "OpenRouter and NVIDIA NIM both expose OpenAI-compatible endpoints. Custom lets you point at a local server such as llama.cpp or Ollama."))
            }

            Section {
                HStack(spacing: 8) {
                    Group {
                        if showKey {
                            TextField(L10n.t("API-ключ", "API key"), text: $keyInput)
                        } else {
                            SecureField(L10n.t("API-ключ", "API key"), text: $keyInput)
                        }
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    Button {
                        showKey.toggle()
                    } label: {
                        Image(systemName: showKey ? "eye.slash" : "eye")
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 10) {
                    Button(L10n.t("Сохранить ключ", "Save key")) { saveKey() }
                        .buttonStyle(PrimaryButtonStyle())
                    Button(L10n.t("Удалить", "Delete")) {
                        environment.deleteAPIKey(for: environment.settings.provider)
                        keyInput = ""
                        statusMessage = L10n.t("Ключ удалён", "Key deleted")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    Spacer()
                }

                if let statusMessage {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
            } header: {
                Text(L10n.t("API-ключ", "API key"))
            } footer: {
                Text(L10n.t("Ключ хранится только в Keychain этого устройства. Он не попадает в репозиторий, логи и никуда, кроме выбранного вами провайдера.", "The key is stored only in this device's Keychain. It is never committed, logged or sent anywhere except your chosen provider."))
            }

            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("Выбранная модель", "Selected model")).font(.caption).foregroundStyle(Palette.textSecondary)
                        Text(environment.settings.model)
                            .font(.system(size: 13, design: .monospaced))
                            .lineLimit(2)
                    }
                    Spacer()
                    Button {
                        Task { await environment.refreshModels() }
                    } label: {
                        if environment.isLoadingModels {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(environment.isLoadingModels)
                }

                if let error = environment.modelError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(Palette.danger)
                }

                ForEach(filtered) { model in
                    Button {
                        environment.saveSettings { $0.model = model.id }
                        statusMessage = L10n.t("Выбрана \(model.id)", "Selected \(model.id)")
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(model.name)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(Palette.textPrimary)
                                    .multilineTextAlignment(.leading)
                                Text(model.id)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Palette.textTertiary)
                                if !model.subtitle.isEmpty {
                                    Text(model.subtitle)
                                        .font(.system(size: 11))
                                        .foregroundStyle(Palette.textSecondary)
                                }
                            }
                            Spacer()
                            if model.id == environment.settings.model {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Palette.accent)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text(L10n.t("Модели", "Models"))
            } footer: {
                Text(L10n.t("Бесплатные модели отмечает провайдер. Поддержка изображений определяется по имени модели и показывается как подсказка.", "Free models are marked by the provider. Vision support is inferred from the model name and shown as a hint."))
            }
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle(L10n.t("AI-модели", "AI Models"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: L10n.t("Фильтр моделей", "Filter models"))
        .task {
            if environment.models.isEmpty {
                await environment.refreshModels()
            }
        }
    }

    private var providerBinding: Binding<LLMProviderID> {
        Binding(
            get: { environment.settings.provider },
            set: { provider in
                environment.saveSettings { settings in
                    settings.provider = provider
                    settings.model = ModelCatalog.fallbackModel(for: provider)
                }
                environment.refreshAPIKeyState()
                keyInput = ""
                statusMessage = nil
                Task { await environment.refreshModels() }
            }
        )
    }

    private var baseURLBinding: Binding<String> {
        Binding(
            get: { environment.settings.customBaseURL },
            set: { value in environment.saveSettings { $0.customBaseURL = value } }
        )
    }

    private func saveKey() {
        do {
            try environment.saveAPIKey(keyInput, for: environment.settings.provider)
            statusMessage = keyInput.isEmpty ? L10n.t("Ключ удалён", "Key removed") : L10n.t("Ключ сохранён в Keychain", "Key saved to Keychain")
            keyInput = ""
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}
