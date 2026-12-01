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
}
