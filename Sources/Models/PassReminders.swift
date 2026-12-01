import Foundation
import UserNotifications

/// Local notifications ahead of the pass's next event (departure, pickup
/// deadline, charge date). Scheduling is per-pass and idempotent: the
/// notification id is the pass id, so re-scheduling replaces the old one.
enum PassReminders {
    static let leadSeconds: TimeInterval = 30 * 60

    static func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        if let settings = try? await center.notificationSettings(),
           settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional {
            return true
        }
        return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// When to fire for an event at `eventDate`: 30 minutes ahead, or just
    /// before the event when 30 minutes have already passed. `nil` when the
    /// event is too close or gone — a notification in the past is dropped
    /// silently by the system, which reads as a broken promise.
    static func fireDate(eventDate: Date, now: Date = Date()) -> Date? {
        let lead = eventDate.addingTimeInterval(-leadSeconds)
        if lead > now.addingTimeInterval(5) {
            return lead
        }
        if eventDate > now.addingTimeInterval(5) {
            return eventDate.addingTimeInterval(-5)
        }
        return nil
    }

    @MainActor
    static func schedule(for pass: Pass) -> Bool {
        guard let eventDate = pass.presentation.countdownEnd,
              let fire = fireDate(eventDate: eventDate) else {
            return false
        }
        let presentation = pass.presentation
        let content = UNMutableNotificationContent()
        content.title = "喵卡 · \(presentation.title)"
        content.body = presentation.countdownLabel.map { "\($0)：\(PassFormatter.dateTime(eventDate))" }
            ?? PassFormatter.dateTime(eventDate)
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: max(fire.timeIntervalSinceNow, 5),
            repeats: false)
        let request = UNNotificationRequest(identifier: pass.id.uuidString,
                                            content: content,
                                            trigger: trigger)
        UNUserNotificationCenter.current().add(request)
        return true
    }

    static func cancel(id: UUID) {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [id.uuidString])
    }

    static func cancel(ids: [UUID]) {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: ids.map(\.uuidString))
    }
}
