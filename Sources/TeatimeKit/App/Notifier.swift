import UserNotifications

/// Tells the user when a session ended without them.
final class Notifier {
    private var hasAsked = false

    /// Asks when the first session starts, because that's when the notifications make sense.
    func requestPermissionOnce() {
        guard !hasAsked else { return }
        hasAsked = true
        Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
    }

    func sessionEnded(_ reason: StopReason) {
        guard let explanation = reason.explanation else { return }
        let content = UNMutableNotificationContent()
        content.title = "Your Mac can sleep again"
        content.body = "\(explanation)."
        content.sound = .default
        let request = UNNotificationRequest(identifier: "session-ended", content: content, trigger: nil)
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }
}
