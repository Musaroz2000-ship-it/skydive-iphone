import SwiftUI
import SkydiveCore

struct SettingsView: View {
    @EnvironmentObject private var environment: AppEnvironment

    @State private var nodeToken = ""
    @State private var nodeTokenStatus = ""

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Temperature")
                        Spacer()
                        Text(String(format: "%.2f", environment.settings.temperature))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Palette.textSecondary)
                    }
                    Slider(value: bind(\.temperature), in: 0...1.2, step: 0.05)
                        .tint(Palette.accent)
                }
                Stepper("Max output tokens: \(environment.settings.maxTokens)", value: bind(\.maxTokens), in: 256...8000, step: 256)
                Stepper("Max actions per task: \(environment.settings.maxSteps)", value: bind(\.maxSteps), in: 1...60)
                Stepper("Max replans: \(environment.settings.maxReplans)", value: bind(\.maxReplans), in: 0...8)
            } header: {
                Text("Model behaviour")
            } footer: {
                Text("Lower temperature keeps plans predictable. The action limit stops a runaway loop.")
            }

            Section {
                Toggle("Send screen frames to the model", isOn: bind(\.sendScreenImages))
                Toggle("Auto-approve low-risk actions", isOn: bind(\.autoApproveLowRisk))
            } header: {
                Text("Safety")
            } footer: {
                Text("Screen frames are only sent when this is on, and only to your configured provider. Sensitive fields such as passwords are stripped before anything leaves the device. Confirmation is always required for shortcuts, opening other apps and the Mac node.")
            }

            Section {
                Toggle("Speak answers aloud", isOn: bind(\.speakAnswers))
                HStack {
                    Text("Speech rate")
                    Slider(value: bind(\.speechRate), in: 0.35...0.6)
                        .tint(Palette.accentSecondary)
                }
            } header: {
                Text("Voice")
            }

            Section {
                Picker("Search engine", selection: bind(\.searchEngine)) {
                    ForEach(AgentSettings.SearchEngine.allCases, id: \.self) { engine in
                        Text(engine.displayName).tag(engine)
                    }
                }
            } header: {
                Text("Web")
            } footer: {
                Text("Search runs in the in-app browser, so the agent can read and click the results page.")
            }

            Section {
                Toggle("Enable Mac node", isOn: bind(\.externalNodeEnabled))
                TextField("http://192.168.1.10:8100", text: bind(\.externalNodeURL))
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Default bundle id (Safari)", text: bind(\.externalBundleID))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                HStack(spacing: 8) {
                    SecureField("Shared node token", text: $nodeToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Save") {
                        do {
                            try environment.saveMacNodeToken(nodeToken)
                            nodeToken = ""
                            nodeTokenStatus = "Token stored in Keychain"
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
                    Button("Test connection") {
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
                Text("Mac execution node")
            } footer: {
                Text("The node is the only way to send real taps into other apps. Run mac-node/skydive_node.py on a Mac with the iPhone connected; every tap is confirmed in the app first.")
            }

            Section {
                TextEditor(text: bind(\.systemPromptExtra))
                    .frame(minHeight: 90)
                    .font(.system(size: 13))
            } header: {
                Text("Extra instructions")
            } footer: {
                Text("Appended to the system prompt. Use it for tone, language or domain preferences.")
            }

            Section {
                Button("Reset all settings") {
                    environment.resetSettings()
                }
                .foregroundStyle(Palette.danger)
            }
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle("Agent Settings")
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
