import Foundation

/// Pure helpers for the 回顾 page (month grid, day grouping) and for exporting
/// a pass to the system Calendar/Reminders. No SwiftUI, no EventKit: the tests
/// must be able to run without touching privacy prompts.
enum PassHistoryModel {
    /// Day cells for a month grid. `nil` pads the first and last week so every
    /// row has seven cells and each day lands under its weekday column.
    static func monthGrid(month: Date, calendar: Calendar = .current) -> [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: month),
              let dayCount = calendar.range(of: .day, in: .month, for: month)?.count else {
            return []
        }
        let firstWeekday = calendar.component(.weekday, from: interval.start)
        let leading = (firstWeekday - calendar.firstWeekday + 7) % 7
        var cells: [Date?] = Array(repeating: nil, count: leading)
        for offset in 0..<dayCount {
            cells.append(calendar.date(byAdding: .day, value: offset, to: interval.start))
        }
        while cells.count % 7 != 0 { cells.append(nil) }
        return cells
    }

    static func monthLabel(_ month: Date, calendar: Calendar = .current) -> String {
        let year = calendar.component(.year, from: month)
        let monthNumber = calendar.component(.month, from: month)
        return "\(year)年\(monthNumber)月"
    }

    /// Completed passes keyed by the start of the day they were finished, so
    /// the calendar can put a dot on that day.
    static func completedByDay(_ passes: [Pass], calendar: Calendar = .current) -> [Date: [Pass]] {
        var grouped: [Date: [Pass]] = [:]
        for pass in passes {
            guard let completedAt = pass.completedAt else { continue }
            let day = calendar.startOfDay(for: completedAt)
            grouped[day, default: []].append(pass)
        }
        return grouped
    }

    /// Active passes pinned to the day their event happens — the calendar half
    /// of 浮屏's 「安排」: upcoming passes show up on their day, used ones as stubs.
    static func scheduledByDay(_ passes: [Pass], now: Date = Date(), calendar: Calendar = .current) -> [Date: [Pass]] {
        var grouped: [Date: [Pass]] = [:]
        for pass in passes where !pass.isCompleted {
            guard let event = pass.presentation.countdownEnd, event > now else { continue }
            let day = calendar.startOfDay(for: event)
            grouped[day, default: []].append(pass)
        }
        return grouped
    }
}

/// 浮屏 groups the list by when the event happens, not by completion.
enum PassTimeBucket: String, Equatable {
    case today
    case later
    case anytime
    case expired
}

enum PassBuckets {
    static func bucket(for pass: Pass, now: Date = Date(), calendar: Calendar = .current) -> PassTimeBucket? {
        guard !pass.isCompleted else { return nil }
        // anchorDate survives a past date (unlike the future-only
        // presentation.countdownEnd), so a departed train or lapsed voucher is
        // pulled out into 已过期 instead of hiding among the undated 随时 passes.
        guard let anchor = pass.anchorDate else { return .anytime }
        if calendar.isDate(anchor, inSameDayAs: now) { return .today }
        return anchor < now ? .expired : .later
    }
}

struct PassEventDraft: Equatable {
    var title: String
    var start: Date
    var end: Date
    var location: String?
    var notes: String?
}

enum PassEventExport {
    /// Only time-anchored passes become events. A voucher deadline is not
    /// something you attend, so those return nil and the buttons stay hidden.
    static func eventStart(_ pass: Pass) -> Date? {
        switch pass.type {
        case .train: return pass.fields.date("depart_at")
        case .flight: return pass.fields.firstDate("boarding_time", "depart_at")
        case .movie, .show: return pass.fields.date("start_at")
        case .ride: return pass.fields.date("ride_at")
        default: return nil
        }
    }

    static func eventEnd(start: Date, pass: Pass) -> Date {
        if let arrive = pass.fields.date("arrive_at"), arrive > start {
            return arrive
        }
        // A flight event starts at boarding; wheels-off is then the natural end.
        if let depart = pass.fields.date("depart_at"), depart > start {
            return depart
        }
        if let minutes = pass.fields.number("duration_min"), minutes > 0 {
            return start.addingTimeInterval(minutes * 60)
        }
        return start.addingTimeInterval(2 * 3600)
    }

    static func draft(for pass: Pass, now: Date = Date()) -> PassEventDraft? {
        guard !pass.isCompleted, let start = eventStart(pass), start > now else { return nil }
        let presentation = pass.presentation
        let title: String
        switch pass.type {
        case .movie, .show:
            title = presentation.primary == "—"
                ? presentation.title
                : "\(presentation.title)（\(presentation.primary)）"
        default:
            title = presentation.primary == "—"
                ? presentation.title
                : "\(presentation.primary) \(presentation.title)"
        }
        return PassEventDraft(title: title,
                              start: start,
                              end: eventEnd(start: start, pass: pass),
                              location: location(for: pass),
                              notes: notes(for: pass))
    }

    static func location(for pass: Pass) -> String? {
        switch pass.type {
        case .train: return pass.fields.text("from_station")
        case .flight: return pass.fields.text("from_airport")
        case .movie: return pass.fields.firstText("cinema", "venue")
        case .show: return pass.fields.firstText("venue", "cinema")
        case .ride: return pass.fields.firstText("pickup_point", "destination")
        default: return nil
        }
    }

    private static let noteKeys = [
        "carriage", "seat", "seat_class", "gate", "platform",
        "terminal_from", "boarding_time", "pnr", "passenger",
        "screen", "language", "version",
        "destination", "plate_no", "vehicle", "driver_phone_tail",
    ]

    static func notes(for pass: Pass) -> String? {
        var lines: [String] = []
        for key in noteKeys {
            guard let value = pass.fields[key],
                  let text = value.displayText, !text.isEmpty else { continue }
            if let raw = value.stringValue, let date = PassDateParser.parse(raw) {
                lines.append("\(PassFieldLabels.label(for: key))：\(PassFormatter.dateTime(date))")
            } else {
                lines.append("\(PassFieldLabels.label(for: key))：\(text)")
            }
        }
        lines.append("由喵卡添加")
        return lines.joined(separator: "\n")
    }
}
