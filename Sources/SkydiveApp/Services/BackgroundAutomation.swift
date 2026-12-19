import Foundation
import BackgroundTasks
import UserNotifications
import SkydiveCore

/// Real, OS-scheduled background work. iOS decides the exact time, so this is documented as
/// best-effort rather than a cron replacement.
@MainActor
final class BackgroundAutomation {
    static let taskIdentifier = "com.skydive.agent.refresh"
    static let queueKey = "agent.queued.goals"

    var onRefresh: (@Sendable () async -> Void)?

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskIdentifier, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Task { @MainActor in
                BackgroundAutomation.shared.handle(refreshTask)
            }
        }
    }

    static let shared = BackgroundAutomation()

    func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: Self.taskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // Simulator and devices with Background App Refresh disabled reject the request.
            print("BGTaskScheduler submit failed: \(error.localizedDescription)")
        }
    }

    func cancel() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.taskIdentifier)
    }

    private func handle(_ task: BGAppRefreshTask) {
        schedule()
        let work = Task { @MainActor in
            await onRefresh?()
            task.setTaskCompleted(success: true)
        }
        task.expirationHandler = {
            work.cancel()
        }
    }

    // MARK: - Queue

    static var queuedGoals: [String] {
        UserDefaults.standard.stringArray(forKey: queueKey) ?? []
    }

    static func setQueuedGoals(_ goals: [String]) {
        UserDefaults.standard.set(goals, forKey: queueKey)
    }

    static func postNotification(title: String, body: String) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            center.add(request, withCompletionHandler: nil)
        }
    }
}
