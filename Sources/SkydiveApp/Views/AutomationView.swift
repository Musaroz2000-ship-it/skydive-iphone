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
                Toggle(L10n.t("Фоновые запуски", "Background runs"), isOn: Binding(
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
                Text(L10n.t("iOS запускает фоновое обновление по своему решению — обычно через минуты или часы, и никогда при включённом режиме энергосбережения. Очередь ниже обрабатывается по одной задаче, без интерфейса, а рискованные действия блокируются, а не подтверждаются.", "iOS runs background refresh when it decides to — usually minutes to hours later, and never while Low Power Mode blocks it. The queue below is processed one goal at a time, without UI, and risky actions are blocked instead of confirmed."))
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
            } header: {
                Text(L10n.t("Запланированная работа", "Scheduled work"))
            }

            Section {
                HStack(spacing: 8) {
                    TextField(L10n.t("Добавить задачу в очередь", "Queue a goal for later"), text: $newGoal, axis: .vertical)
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
                        Text(runningGoal == nil ? L10n.t("Выполнить задачу из очереди", "Run queued goal now") : L10n.t("Выполняю…", "Running…"))
                    }
                }
                .disabled(environment.queuedGoals.isEmpty || runningGoal != nil)

                if let lastResult {
                    Text(lastResult)
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
            } header: {
                Text(L10n.t("Очередь", "Queue"))
            }

            Section {
                Text(L10n.t("Ярлыки объединяют действия приложений и системы. Skydive умеет запускать ярлык по имени, а внутрь ярлыка можно добавить «Запустить задачу Skydive», чтобы Siri или автоматизация запускали агента.", "Shortcuts can chain app actions and system actions. Skydive can run one by name, and you can put “Run Skydive task” inside a shortcut so Siri or an automation starts the agent."))
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                Button(L10n.t("Открыть «Команды»", "Open Shortcuts")) {
                    if let url = URL(string: "shortcuts://"), UIApplication.shared.canOpenURL(url) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(SecondaryButtonStyle())
            } header: {
                Text(L10n.t("Ярлыки", "Shortcuts"))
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
                    Button(L10n.t("Проверить узел", "Check node")) {
                        Task { await environment.checkExternalNode() }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    Spacer()
                    Text(environment.externalNodeStatus)
                        .font(.caption)
                        .foregroundStyle(environment.externalNodeReachable ? Palette.success : Palette.textSecondary)
                        .multilineTextAlignment(.trailing)
                }

                Text(L10n.t("""
                1. Подключите iPhone к Mac кабелем.
                2. Установите idb: brew tap facebook/fb && brew install idb-companion && pip3 install fb-idb
                3. Запустите: python3 mac-node/skydive_node.py --port 8100
                4. Укажите LAN-адрес Mac здесь и включите узел в настройках агента.
                """, """
                1. Connect the iPhone to a Mac with a cable.
                2. Install idb: brew tap facebook/fb && brew install idb-companion && pip3 install fb-idb
                3. Run: python3 mac-node/skydive_node.py --port 8100
                4. Put the Mac's LAN address here and enable the node in Agent Settings.
                """))
                .font(.caption.monospaced())
                .foregroundStyle(Palette.textSecondary)
            } header: {
                Text(L10n.t("Mac-узел выполнения", "Mac execution node"))
            } footer: {
                Text(L10n.t("Узел — единственный поддерживаемый способ нажимать внутри других приложений. Он получает точные координаты от агента, а приложение спрашивает вас перед каждым нажатием.", "The node is the only supported way to tap inside other apps. It receives explicit coordinates from the agent, and the app asks you before every tap."))
            }
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle(L10n.t("Автоматизация", "Automation"))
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
