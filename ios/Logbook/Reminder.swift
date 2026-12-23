import UserNotifications

/// Tells about the end of a round and of a break while the app is not in front.
final class Reminder: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    private var latest = 0

    func serve(_ planner: Planner) {
        center.delegate = self
        planner.remind = { [weak self] in self?.plan($0) }
    }
    private func plan(_ alarms: [Focus.Alarm]) {
        latest += 1
        let mine = latest
        center.removePendingNotificationRequests(withIdentifiers: ["focus 0", "focus 1"])
        guard !alarms.isEmpty else { return }
        // iOS asks once, at the first focus.
        center.requestAuthorization(options: [.alert, .sound]) { allowed, _ in
            DispatchQueue.main.async { [self] in
                // The focus can have changed while the question was open.
                guard allowed, mine == latest else { return }
                for (at, alarm) in alarms.enumerated() where alarm.at.timeIntervalSinceNow > 0 {
                    let content = UNMutableNotificationContent()
                    content.title = "Logbook"
                    content.body = alarm.text
                    content.sound = .default
                    center.add(UNNotificationRequest(identifier: "focus \(at)", content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: alarm.at.timeIntervalSinceNow, repeats: false)))
                }
            }
        }
    }
    /// In front the page itself shows it, so only the sound is left.
    func userNotificationCenter(_: UNUserNotificationCenter, willPresent _: UNNotification) async -> UNNotificationPresentationOptions { .sound }
}
