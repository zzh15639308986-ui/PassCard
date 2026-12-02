import Foundation

/// One upcoming system Calendar event or Reminders item, flattened so the
/// conversion to a Pass is pure and testable without EventKit.
struct ImportedEvent: Equatable {
    var title: String
    var start: Date
    var end: Date?
    var location: String?
    /// Where it came from, e.g. a calendar name or 「提醒事项」.
    var source: String?
    /// EventKit item id for reminders, so the source reminder can be checked
    /// off after it becomes a pass. nil for calendar events (read-only).
    var sourceID: String? = nil
}

enum PassImport {
    static func pass(from event: ImportedEvent) -> Pass {
        var fields: PassFields = [
            "title": .string(event.title),
            "start_at": .string(iso(event.start)),
        ]
        if let end = event.end, end > event.start {
            fields["end_at"] = .string(iso(end))
        }
        if let location = event.location, !location.isEmpty {
            fields["location"] = .string(location)
        }
        if let source = event.source, !source.isEmpty {
            fields["notes"] = .string("来自\(source)")
        }
        return Pass(type: .event, fields: fields)
    }

    /// Identity is title + start minute; importing twice must not duplicate
    /// the whole calendar.
    static func dedupeKey(_ event: ImportedEvent) -> String {
        key(title: event.title, start: event.start)
    }

    static func key(title: String, start: Date) -> String {
        "\(title)|\(iso(start))"
    }

    /// The stored-side twin of dedupeKey, for passes already in the store.
    static func key(of pass: Pass) -> String? {
        guard pass.type == .event,
              let title = pass.fields.text("title"),
              let start = pass.fields.date("start_at") else { return nil }
        return key(title: title, start: start)
    }

    static func dedupe(_ events: [ImportedEvent], against existing: [Pass]) -> [ImportedEvent] {
        let seen = Set(existing.compactMap { pass -> String? in
            guard pass.type == .event,
                  let title = pass.fields.text("title"),
                  let start = pass.fields.date("start_at") else { return nil }
            return "\(title)|\(iso(start))"
        })
        var result: [ImportedEvent] = []
        var batch = Set<String>()
        for event in events {
            let key = dedupeKey(event)
            guard !seen.contains(key), !batch.contains(key) else { continue }
            batch.insert(key)
            result.append(event)
        }
        return result
    }

    /// Local naive ISO — the same shape PassDateParser reads back, so the
    /// stored field survives a round trip without timezone drift.
    private static let isoFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return formatter
    }()

    static func iso(_ date: Date) -> String { isoFormatter.string(from: date) }
}
