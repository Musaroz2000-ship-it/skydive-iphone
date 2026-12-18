import SwiftUI
import UIKit
import SkydiveCore

struct AutomationView: View {
    @EnvironmentObject private var environment: AppEnvironment

    @State private var newGoal = ""
    @State private var runningGoal: String?
    @State private var lastResult: String?

    var body: some View {
        Form {
            Section {
                Toggle("Background runs", isOn: Binding(
                    get: { environment.settings.backgroundAutomationEnabled },
                    set: { enabled in
                        environment.saveSettings { $0.backgroundAutomationEnabled = enabled }
                        if enabled {
                            environment.automation.schedule()
                        } else {
                            environment.automation.cancel()
                        }
                    }
                ))
                Text("iOS runs background refresh when it decides to — usually minutes to hours later, and never while Low Power Mode blocks it. The queue below is processed one goal at a time, without UI, and risky actions are blocked instead of confirmed.")
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
            } header: {
                Text("Scheduled work")
            }

            Section {
                HStack(spacing: 8) {
                    TextField("Queue a goal for later", text: $newGoal, axis: .vertical)
                        .lineLimit(1...3)
                    Button {
                        environment.enqueueGoal(newGoal)
                        newGoal = ""
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(Palette.accent)
                    }
                    .buttonStyle(.plain)
                    .disabled(newGoal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                ForEach(Array(environment.queuedGoals.enumerated()), id: \.offset) { index, goal in
                    HStack(alignment: .top, spacing: 8) {
                        Text(goal)
                            .font(.system(size: 13))
                        Spacer()
                        Button {
                            environment.removeQueuedGoal(at: index)
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(Palette.danger)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Button {
                    runFirstQueuedGoal()
                } label: {
                    HStack {
                        if runningGoal != nil { ProgressView().padding(.trailing, 4) }
                        Text(runningGoal == nil ? "Run queued goal now" : "Running…")
                    }
                }
                .disabled(environment.queuedGoals.isEmpty || runningGoal != nil)

                if let lastResult {
                    Text(lastResult)
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
            } header: {
                Text("Queue")
            }

            Section {
                Text("Shortcuts can chain app actions and system actions. Skydive can run one by name, and you can put “Run Skydive task” inside a shortcut so Siri or an automation starts the agent.")
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                Button("Open Shortcuts") {
                    if let url = URL(string: "shortcuts://"), UIApplication.shared.canOpenURL(url) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(SecondaryButtonStyle())
            } header: {
                Text("Shortcuts")
            }

            Section {
                TextField("http://192.168.1.10:8100", text: Binding(
                    get: { environment.settings.externalNodeURL },
                    set: { value in environment.saveSettings { $0.externalNodeURL = value } }
                ))
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

                HStack {
                    Button("Check node") {
                        Task { await environment.checkExternalNode() }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    Spacer()
                    Text(environment.externalNodeStatus)
                        .font(.caption)
                        .foregroundStyle(environment.externalNodeReachable ? Palette.success : Palette.textSecondary)
                        .multilineTextAlignment(.trailing)
                }

                Text("""
                1. Connect the iPhone to a Mac with a cable.
                2. Install idb: brew tap facebook/fb && brew install idb-companion && pip3 install fb-idb
                3. Run: python3 mac-node/skydive_node.py --port 8100
                4. Put the Mac's LAN address here and enable the node in Agent Settings.
                """)
                .font(.caption.monospaced())
                .foregroundStyle(Palette.textSecondary)
            } header: {
                Text("Mac execution node")
            } footer: {
                Text("The node is the only supported way to tap inside other apps. It receives explicit coordinates from the agent, and the app asks you before every tap.")
            }
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle("Automation")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func runFirstQueuedGoal() {
        guard let goal = environment.queuedGoals.first else { return }
        runningGoal = goal
        lastResult = nil
        Task {
            let outcome = await environment.runHeadless(goal: goal)
            runningGoal = nil
            lastResult = "\(outcome.status.rawValue): \(outcome.summary)"
            if environment.queuedGoals.first == goal {
                environment.removeQueuedGoal(at: 0)
            }
        }
    }
}
