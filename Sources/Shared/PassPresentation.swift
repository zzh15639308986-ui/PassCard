import Foundation
import SwiftUI

struct PassPresentation: Equatable {
    var title: String
    var primary: String
    var secondary: String
    /// Set when the pass refers to a moment that has not happened yet; the
    /// Dynamic Island turns it into a live countdown.
    var countdownEnd: Date?
    var countdownLabel: String?

    static let empty = PassPresentation(title: "凭证", primary: "—", secondary: "", countdownEnd: nil, countdownLabel: nil)
}

extension PassType {
    var tint: Color {
        switch self {
        case .pickupFood: return .orange
        case .pickupParcel: return .brown
        case .train: return .blue
        case .flight: return .indigo
        case .movie: return .red
        case .show: return .pink
        case .ride: return .green
        case .voucher: return .purple
        case .subscription: return .teal
        case .event: return .cyan
        case .unknown: return .gray
        }
    }
}

enum PassFormatter {
    private static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let priceFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        return formatter
    }()

    static func dateTime(_ date: Date) -> String { dateTimeFormatter.string(from: date) }

    static func clock(_ date: Date) -> String { timeFormatter.string(from: date) }

    /// Same day collapses to just the clock time, which is all that fits on the
    /// Lock Screen row.
    static func shortDate(_ date: Date, now: Date = Date()) -> String {
        if Calendar.current.isDate(date, inSameDayAs: now) {
            return timeFormatter.string(from: date)
        }
        return dateTime(date)
    }

    static func price(_ value: Double, currency: String?) -> String {
        guard let text = priceFormatter.string(from: NSNumber(value: value)) else {
            return String(value)
        }
        let symbol = (currency == nil || currency?.isEmpty == true) ? "¥" : currency!
        return "\(symbol)\(text)"
    }
}

/// 「4小时28分」 — the compact duration 浮屏 prints on rail cards. Lives in
/// Shared because the widget builds route layouts from it too.
enum PassDuration {
    static func text(from start: Date, to end: Date) -> String? {
        text(minutes: end.timeIntervalSince(start) / 60)
    }

    static func text(minutes: Double) -> String? {
        let whole = Int(minutes)
        guard whole > 0 else { return nil }
        let hours = whole / 60
        let mins = whole % 60
        if hours == 0 { return "\(mins)分" }
        return mins == 0 ? "\(hours)小时" : "\(hours)小时\(mins)分"
    }
}

extension Pass {
    var presentation: PassPresentation {
        let f = fields
        switch type {
        case .pickupFood:
            return PassPresentation(
                title: f.text("store") ?? "取餐",
                primary: f.text("code") ?? "—",
                secondary: compact([
                    f.text("order_no").map { "单号 \($0)" },
                    f.date("pickup_by").map { "\(PassFormatter.shortDate($0)) 前取" },
                    f.text("location"),
                ]),
                countdownEnd: futureDate(f.date("pickup_by")),
                countdownLabel: countdownLabel(for: f.date("pickup_by"), verb: "取餐"))

        case .pickupParcel:
            // 排序：上=品牌(承运商)、中=取件码、下=地点(驿站)。
            return PassPresentation(
                title: f.text("carrier") ?? f.text("station") ?? "快递",
                primary: f.text("code") ?? "—",
                secondary: compact([
                    f.text("station"),
                    f.date("expires_at").map { "\(PassFormatter.shortDate($0)) 到期" },
                ]),
                countdownEnd: futureDate(f.date("expires_at")),
                countdownLabel: countdownLabel(for: f.date("expires_at"), verb: "到期"))

        case .train:
            return PassPresentation(
                title: route(from: f.text("from_station"), to: f.text("to_station"), fallback: "火车行程"),
                primary: f.text("train_no") ?? "—",
                secondary: compact([
                    unit(f.text("carriage"), "车"),
                    f.text("seat"),
                    f.text("seat_class"),
                    f.date("depart_at").map { PassFormatter.shortDate($0) },
                    f.text("gate").map { withSuffix($0, "检票口") },
                ]),
                countdownEnd: futureDate(f.date("depart_at")),
                countdownLabel: countdownLabel(for: f.date("depart_at"), verb: "发车"))

        case .flight:
            return PassPresentation(
                title: route(from: f.text("from_airport"), to: f.text("to_airport"), fallback: "航班"),
                primary: f.text("flight_no") ?? "—",
                secondary: compact([
                    f.date("depart_at").map { PassFormatter.shortDate($0) },
                    f.text("terminal_from").map { "T\($0)" },
                    f.text("gate").map { "\($0)登机口" },
                    f.text("seat"),
                ]),
                countdownEnd: futureDate(f.firstDate("boarding_time", "depart_at")),
                countdownLabel: countdownLabel(for: f.firstDate("boarding_time", "depart_at"), verb: "登机"))

        case .movie, .show:
            let venue = type == .movie
                ? f.firstText("cinema", "venue")
                : f.firstText("venue", "cinema")
            return PassPresentation(
                title: f.text("title") ?? type.label,
                primary: venue ?? "—",
                secondary: compact([
                    f.date("start_at").map { PassFormatter.shortDate($0) },
                    unit(f.text("screen"), "厅"),
                    f.text("seat"),
                    f.text("language"),
                    f.text("version"),
                ]),
                countdownEnd: futureDate(f.date("start_at")),
                countdownLabel: countdownLabel(for: f.date("start_at"), verb: "开场"))

        case .ride:
            return PassPresentation(
                title: f.text("destination") ?? f.text("pickup_point") ?? "行程",
                primary: f.text("plate_no") ?? "—",
                secondary: compact([
                    f.text("platform"),
                    f.text("vehicle_color"),
                    f.text("vehicle"),
                    f.date("ride_at").map { PassFormatter.shortDate($0) },
                ]),
                countdownEnd: futureDate(f.date("ride_at")),
                countdownLabel: countdownLabel(for: f.date("ride_at"), verb: "上车"))

        case .voucher:
            return PassPresentation(
                title: f.text("merchant") ?? "兑换券",
                primary: f.text("code") ?? "—",
                secondary: compact([
                    f.text("value"),
                    f.date("expires_at").map { "\(PassFormatter.shortDate($0)) 到期" },
                    f.text("terms"),
                ]),
                countdownEnd: futureDate(f.date("expires_at")),
                countdownLabel: countdownLabel(for: f.date("expires_at"), verb: "到期"))

        case .subscription:
            let amount = f.number("price").map { PassFormatter.price($0, currency: f.text("currency")) }
            return PassPresentation(
                title: f.text("service") ?? "订阅",
                primary: amount ?? f.text("cycle") ?? "—",
                secondary: compact([
                    amount == nil ? nil : cycleLabel(f.text("cycle")),
                    f.date("next_charge_at").map { "\(PassFormatter.shortDate($0)) 扣款" },
                    f.text("status").map { subscriptionStatusLabel($0) },
                ]),
                countdownEnd: futureDate(f.date("next_charge_at")),
                countdownLabel: countdownLabel(for: f.date("next_charge_at"), verb: "扣款"))

        case .event:
            return PassPresentation(
                title: f.text("title") ?? "日程",
                primary: f.date("start_at").map { PassFormatter.dateTime($0) } ?? "—",
                secondary: compact([
                    f.text("location"),
                    f.text("notes"),
                ]),
                countdownEnd: futureDate(f.date("start_at")),
                countdownLabel: countdownLabel(for: f.date("start_at"), verb: "开始"))

        case .unknown:
            return PassPresentation(
                title: "未识别的凭证",
                primary: f.text("code") ?? f.text("notes") ?? "—",
                secondary: f.text("location") ?? "",
                countdownEnd: nil,
                countdownLabel: nil)
        }
    }

    /// The pass's own temporal anchor, kept whether it is in the past or the
    /// future. `presentation.countdownEnd` deliberately drops past dates (via
    /// `futureDate`) so live countdowns never run backwards — but that also
    /// means an expired ticket and an undated voucher both look "dateless" to
    /// the list. This mirrors the exact field each type counts down to, without
    /// the future-only filter, so `PassBuckets` can tell "already over" apart
    /// from "never had a date".
    var anchorDate: Date? {
        let f = fields
        switch type {
        case .pickupFood: return f.date("pickup_by")
        case .pickupParcel: return f.date("expires_at")
        case .train: return f.date("depart_at")
        case .flight: return f.firstDate("boarding_time", "depart_at")
        case .movie, .show: return f.date("start_at")
        case .ride: return f.date("ride_at")
        case .voucher: return f.date("expires_at")
        case .subscription: return f.date("next_charge_at")
        case .event: return f.date("start_at")
        case .unknown: return nil
        }
    }

    private func route(from: String?, to: String?, fallback: String) -> String {
        switch (from, to) {
        case (let origin?, let destination?): return "\(origin) → \(destination)"
        case (let origin?, nil): return origin
        case (nil, let destination?): return destination
        default: return fallback
        }
    }

    private func compact(_ parts: [String?]) -> String {
        let kept = parts.compactMap { $0 }.filter { !$0.isEmpty }
        return kept.prefix(3).joined(separator: " · ")
    }

    /// The extractor may already have spelled the unit out ("07车"), so only
    /// append it to a bare number.
    private func unit(_ value: String?, _ suffix: String) -> String? {
        guard let value, !value.isEmpty else { return nil }
        let digitsOnly = value.allSatisfy { $0.isNumber }
        return digitsOnly ? "\(value)\(suffix)" : value
    }

    private func withSuffix(_ value: String, _ suffix: String) -> String {
        value.hasSuffix(suffix) ? value : "\(value)\(suffix)"
    }

    /// A countdown only makes sense for a moment still ahead; rendering one for
    /// a past date would show a negative timer on the Lock Screen.
    private func futureDate(_ date: Date?, now: Date = Date()) -> Date? {
        guard let date, date > now else { return nil }
        return date
    }

    private func countdownLabel(for date: Date?, verb: String, now: Date = Date()) -> String? {
        guard let date, date > now else { return nil }
        return verb
    }

    private func cycleLabel(_ raw: String?) -> String? {
        switch raw {
        case "monthly": return "每月"
        case "quarterly": return "每季"
        case "yearly": return "每年"
        case "weekly": return "每周"
        case "one_time": return "一次性"
        default: return nil
        }
    }

    private func subscriptionStatusLabel(_ raw: String) -> String {
        switch raw {
        case "active": return "生效中"
        case "cancelled": return "已取消"
        case "trial": return "试用中"
        case "expired": return "已过期"
        default: return raw
        }
    }
}

extension PassActivityAttributes.ContentState {
    init(_ pass: Pass, now: Date = Date()) {
        let presentation = pass.presentation
        let f = pass.fields
        var origin: String?
        var destination: String?
        var originTime: String?
        var destinationTime: String?
        var durationText: String?
        switch pass.type {
        case .train:
            origin = f.text("from_station")
            destination = f.text("to_station")
            originTime = f.date("depart_at").map { PassFormatter.clock($0) }
            destinationTime = f.date("arrive_at").map { PassFormatter.clock($0) }
            if let depart = f.date("depart_at"), let arrive = f.date("arrive_at") {
                durationText = PassDuration.text(from: depart, to: arrive)
            } else if let minutes = f.number("duration_min") {
                durationText = PassDuration.text(minutes: minutes)
            }
        case .flight:
            origin = f.text("from_airport")
            destination = f.text("to_airport")
            originTime = f.date("depart_at").map { PassFormatter.clock($0) }
            destinationTime = f.date("arrive_at").map { PassFormatter.clock($0) }
            if let depart = f.date("depart_at"), let arrive = f.date("arrive_at") {
                durationText = PassDuration.text(from: depart, to: arrive)
            }
        default:
            break
        }
        self.init(
            title: presentation.title,
            primary: presentation.primary,
            secondary: presentation.secondary,
            symbolName: pass.type.symbolName,
            countdownVerb: presentation.countdownLabel,
            countdownStart: presentation.countdownEnd == nil ? nil : now,
            countdownEnd: presentation.countdownEnd,
            origin: origin,
            destination: destination,
            originTime: originTime,
            destinationTime: destinationTime,
            durationText: durationText,
            // 存解析后的 asset 名而不是原始文字：锁屏按 asset 命中，
            // 让没有 brand 字段的旧卡片也能显示品牌图标和配色。
            brand: pass.brand?.asset)
    }
}
