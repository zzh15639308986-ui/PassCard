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
        var scheduled = false
        if let eventDate = pass.presentation.countdownEnd,
           let fire = fireDate(eventDate: eventDate) {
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
            scheduled = true
        }
        if let wake = arrival(for: pass), let fire = wakeFireDate(arrival: wake.date) {
            let content = UNMutableNotificationContent()
            content.title = "喵卡 · \(wake.title)"
            content.body = wake.body
            content.sound = .default

            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: max(fire.timeIntervalSinceNow, 5),
                repeats: false)
            let request = UNNotificationRequest(identifier: wakeID(pass.id),
                                                content: content,
                                                trigger: trigger)
            UNUserNotificationCenter.current().add(request)
            scheduled = true
        }
        return scheduled
    }

    /// 浮屏's 到站叫醒: rail and air trips get a second notification ahead of
    /// arrival, so a nap on the train does not end at the terminus.
    static func arrival(for pass: Pass) -> (date: Date, title: String, body: String)? {
        let f = pass.fields
        switch pass.type {
        case .train:
            guard let arrive = f.date("arrive_at") else { return nil }
            let station = f.text("to_station")
            return (arrive,
                    "到站叫醒",
                    station.map { "\(PassFormatter.clock(arrive)) 到达\($0)，该收拾东西下车了。" }
                        ?? "\(PassFormatter.clock(arrive)) 到站，该下车了。")
        case .flight:
            guard let arrive = f.date("arrive_at") else { return nil }
            let airport = f.text("to_airport")
            return (arrive,
                    "落地提醒",
                    airport.map { "\(PassFormatter.clock(arrive)) 抵达\($0)。" }
                        ?? "\(PassFormatter.clock(arrive)) 抵达。")
        default:
            return nil
        }
    }

    /// Fire 10 minutes ahead of arrival — enough time to pack up, and a
    /// sleeping passenger still needs a real warning. Too-close arrivals fire
    /// immediately; past arrivals never fire.
    static func wakeFireDate(arrival: Date, now: Date = Date()) -> Date? {
        guard arrival > now.addingTimeInterval(5) else { return nil }
        let lead = arrival.addingTimeInterval(-wakeLeadSeconds)
        return lead > now.addingTimeInterval(5) ? lead : now.addingTimeInterval(5)
    }

    static let wakeLeadSeconds: TimeInterval = 10 * 60

    static func wakeID(_ id: UUID) -> String { id.uuidString + "-wake" }

    static func cancel(id: UUID) {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [id.uuidString, wakeID(id)])
    }

    static func cancel(ids: [UUID]) {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(
                withIdentifiers: ids.flatMap { [$0.uuidString, wakeID($0)] })
    }
}
