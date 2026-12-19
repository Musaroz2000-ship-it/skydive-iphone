import Foundation
import AppIntents
import SkydiveCore

/// Lets Siri and the Shortcuts app start a task. The work happens in the app, so the UI can show
/// progress and ask for confirmations.
struct StartSkydiveTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Выполнить задачу Skydive"
    static let description = IntentDescription("Планирует и выполняет задачу агентом Skydive на этом iPhone.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Задача")
    var goal: String

    init() {}

    init(goal: String) {
        self.goal = goal
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let trimmed = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .result(dialog: "Сначала скажите, что сделать.")
        }
        await MainActor.run {
            AppEnvironment.shared.coordinator.runTask(goal: trimmed)
        }
        return .result(dialog: "Skydive выполняет: \(trimmed)")
    }
}

struct SkydiveShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartSkydiveTaskIntent(),
            phrases: [
                "Запусти задачу в \(.applicationName)",
                "Попроси \(.applicationName) выполнить задачу",
                "Run a task with \(.applicationName)"
            ],
            shortTitle: "Запустить задачу",
            systemImageName: "sparkles"
        )
    }
}
