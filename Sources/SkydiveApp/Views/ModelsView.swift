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
                Picker("Provider", selection: providerBinding) {
                    ForEach(LLMProviderID.allCases) { provider in
                        Text(provider.displayName).tag(provider)
                    }
                }
                if environment.settings.provider == .custom {
                    TextField("Base URL, e.g. http://192.168.1.10:8080/v1", text: baseURLBinding)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Label(
                    environment.hasAPIKey ? "Key stored in the iOS Keychain" : "No key stored",
                    systemImage: environment.hasAPIKey ? "checkmark.seal.fill" : "key"
                )
                .font(.footnote)
                .foregroundStyle(environment.hasAPIKey ? Palette.success : Palette.warning)
            } header: {
                Text("Provider")
            } footer: {
                Text("OpenRouter and NVIDIA NIM both expose OpenAI-compatible endpoints. Custom lets you point at a local server such as llama.cpp or Ollama.")
            }

            Section {
                HStack(spacing: 8) {
                    Group {
                        if showKey {
                            TextField("API key", text: $keyInput)
                        } else {
                            SecureField("API key", text: $keyInput)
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
                    Button("Save key") { saveKey() }
                        .buttonStyle(PrimaryButtonStyle())
                    Button("Delete") {
                        environment.deleteAPIKey(for: environment.settings.provider)
                        keyInput = ""
                        statusMessage = "Key deleted"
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
                Text("API key")
            } footer: {
                Text("The key is stored only in this device's Keychain. It is never committed, logged or sent anywhere except your chosen provider.")
            }

            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Selected model").font(.caption).foregroundStyle(Palette.textSecondary)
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
                        statusMessage = "Selected \(model.id)"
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
                Text("Models")
            } footer: {
                Text("Free models are marked by the provider. Vision support is inferred from the model name and shown as a hint.")
            }
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle("AI Models")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Filter models")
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
            statusMessage = keyInput.isEmpty ? "Key removed" : "Key saved to Keychain"
            keyInput = ""
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}
