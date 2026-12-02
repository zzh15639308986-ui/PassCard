import EventKit
import Foundation

enum PassEventKitError: LocalizedError {
    case calendarAccessDenied
    case remindersAccessDenied
    case noCalendar

    var errorDescription: String? {
        switch self {
        case .calendarAccessDenied:
            return "日历权限被拒绝，去系统设置 → 隐私与安全性 → 日历里允许喵卡后重试。"
        case .remindersAccessDenied:
            return "提醒事项权限被拒绝，去系统设置 → 隐私与安全性 → 提醒事项里允许喵卡后重试。"
        case .noCalendar:
            return "设备上没有可用的日历账户。"
        }
    }
}

/// Write-only for calendars is enough to save an event and asks for less than
/// full access; reminders have no write-only mode on iOS 17.
@MainActor
enum PassEventKit {
    private static let eventStore = EKEventStore()

    static func addToCalendar(_ draft: PassEventDraft) async throws {
        let granted = try await requestAccess { handler in
            eventStore.requestWriteOnlyAccessToEvents(completion: handler)
        }
        guard granted else { throw PassEventKitError.calendarAccessDenied }
        guard let calendar = eventStore.defaultCalendarForNewEvents else {
            throw PassEventKitError.noCalendar
        }

        let event = EKEvent(eventStore: eventStore)
        event.title = draft.title
        event.startDate = draft.start
        event.endDate = draft.end
        event.location = draft.location
        event.notes = draft.notes
        event.calendar = calendar
        try eventStore.save(event, span: .thisEvent)
    }

    static func addToReminders(_ draft: PassEventDraft) async throws {
        let granted = try await requestAccess { handler in
            eventStore.requestFullAccessToReminders(completion: handler)
        }
        guard granted else { throw PassEventKitError.remindersAccessDenied }

        let reminder = EKReminder(eventStore: eventStore)
        reminder.title = draft.title
        reminder.notes = draft.notes
        if let calendar = eventStore.defaultCalendarForNewReminders() {
            reminder.calendar = calendar
        }
        reminder.dueDateComponents = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute], from: draft.start)
        try eventStore.save(reminder, commit: true)
    }

    private static func requestAccess(
        _ request: @escaping (@escaping (Bool, (any Error)?) -> Void) -> Void
    ) async throws -> Bool {
        try await withCheckedThrowingContinuation { continuation in
            request { granted, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: granted)
                }
            }
        }
    }

    // MARK: - Import (浮屏's 「提醒事项和日历自动导进来」)

    /// Auto-collect must stay silent: a permission prompt every time the app
    /// comes forward would be worse than a manual import button.
    static func eventsAccessGranted() -> Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    static func remindersAccessGranted() -> Bool {
        EKEventStore.authorizationStatus(for: .reminders) == .fullAccess
    }

    static func calendarTitles() -> [String] {
        guard eventsAccessGranted() else { return [] }
        return eventStore.calendars(for: .event).map(\.title).sorted()
    }

    static func fetchUpcomingEvents(withinDays days: Int = 14,
                                    onlyTitles: [String] = []) async throws -> [ImportedEvent] {
        // Reading needs full access; the write-only grant used for export
        // cannot see existing events.
        let granted = try await requestAccess { handler in
            eventStore.requestFullAccessToEvents(completion: handler)
        }
        guard granted else { throw PassEventKitError.calendarAccessDenied }

        var calendars: [EKCalendar]? = nil
        if !onlyTitles.isEmpty {
            let wanted = Set(onlyTitles)
            calendars = eventStore.calendars(for: .event).filter { wanted.contains($0.title) }
        }
        let calendar = Calendar.current
        let start = Date()
        guard let end = calendar.date(byAdding: .day, value: days, to: start) else { return [] }
        let predicate = eventStore.predicateForEvents(withStart: start, end: end, calendars: calendars)
        return eventStore.events(matching: predicate).map { event in
            ImportedEvent(title: event.title?.isEmpty == false ? event.title! : "日程",
                          start: event.startDate,
                          end: event.endDate,
                          location: event.location,
                          source: event.calendar.title)
        }
    }

    static func fetchUpcomingReminders(withinDays days: Int = 14) async throws -> [ImportedEvent] {
        let granted = try await requestAccess { handler in
            eventStore.requestFullAccessToReminders(completion: handler)
        }
        guard granted else { throw PassEventKitError.remindersAccessDenied }

        let reminders = try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<[EKReminder], Error>) in
            // The Xcode 26 SDK dropped fetchReminders(matching: nil). A plain
            // NSPredicate(value: true) compiled but crashed EventKit on a real
            // device (it validates that predicates come from its own factory);
            // predicateForReminders(in: nil) is the sanctioned "all reminders".
            let predicate = eventStore.predicateForReminders(in: nil)
            eventStore.fetchReminders(matching: predicate) { list in
                continuation.resume(returning: list ?? [])
            }
        }
        let calendar = Calendar.current
        let now = Date()
        guard let horizon = calendar.date(byAdding: .day, value: days, to: now) else { return [] }
        return reminders.compactMap { reminder in
            guard !reminder.isCompleted,
                  let components = reminder.dueDateComponents,
                  let due = calendar.date(from: components),
                  due > now, due <= horizon else { return nil }
            return ImportedEvent(title: reminder.title?.isEmpty == false ? reminder.title! : "提醒",
                                 start: due,
                                 end: nil,
                                 location: nil,
                                 source: "提醒事项",
                                 sourceID: reminder.calendarItemIdentifier)
        }
    }

    /// 浮屏 checks the source reminder off once it has become a pass. Write
    /// access was already granted by the fetch; failures stay silent because a
    /// half-checked list is cosmetic, not data loss.
    @discardableResult
    static func completeReminders(ids: [String]) async -> Int {
        guard !ids.isEmpty, remindersAccessGranted() else { return 0 }
        let wanted = Set(ids)
        let reminders = try? await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<[EKReminder], Error>) in
            let predicate = eventStore.predicateForReminders(in: nil)
            eventStore.fetchReminders(matching: predicate) { list in
                continuation.resume(returning: list ?? [])
            }
        }
        var done = 0
        for reminder in reminders ?? [] where !reminder.isCompleted && wanted.contains(reminder.calendarItemIdentifier) {
            reminder.isCompleted = true
            if (try? eventStore.save(reminder, commit: true)) != nil { done += 1 }
        }
        return done
    }
}
