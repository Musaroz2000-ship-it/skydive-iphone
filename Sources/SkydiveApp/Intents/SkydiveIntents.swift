import Foundation
import AppIntents
import SkydiveCore

/// Lets Siri and the Shortcuts app start a task. The work happens in the app, so the UI can show
/// progress and ask for confirmations.
struct StartSkydiveTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Run a Skydive task"
    static let description = IntentDescription("Plan and execute a task with the Skydive agent on this iPhone.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Goal", description: "What should Skydive do?")
    var goal: String

    init() {}

    init(goal: String) {
        self.goal = goal
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let trimmed = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .result(dialog: "Tell me what to do first.")
        }
        await MainActor.run {
            AppEnvironment.shared.coordinator.runTask(goal: trimmed)
        }
        return .result(dialog: "Skydive is working on: \(trimmed)")
    }
}

struct SkydiveShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartSkydiveTaskIntent(),
            phrases: [
                "Run a task with \(.applicationName)",
                "Ask \(.applicationName) to do something"
            ],
            shortTitle: "Run task",
            systemImageName: "sparkles"
        )
    }
}
