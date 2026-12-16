import Foundation
import UIKit
import UserNotifications

/// Settings and foreground triggers behind the automatic channels:
/// clipboard pickup, silent calendar/reminder collect, auto-pin on return and
/// the daily scheduled pin. Everything degrades to "do nothing" when the
/// matching toggle is off, so the app never surprises anyone.
@MainActor
enum AutoCollect {
    private static let defaults = UserDefaults.standard

    static var clipboardEnabled: Bool {
        get { defaults.object(forKey: "autoClipboard") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "autoClipboard") }
    }

    static var systemImportEnabled: Bool {
        get { defaults.object(forKey: "autoSystemImport") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "autoSystemImport") }
    }

    static var autoPinOnReturnEnabled: Bool {
        get { defaults.object(forKey: "autoPinOnReturn") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "autoPinOnReturn") }
    }

    static var dailyPinEnabled: Bool {
        get { defaults.bool(forKey: "dailyPinEnabled") }
        set {
            defaults.set(newValue, forKey: "dailyPinEnabled")
            rescheduleDailyNotification()
        }
    }

    static var dailyPinTime: Date {
        get { defaults.object(forKey: "dailyPinTime") as? Date ?? defaultTime }
        set {
            defaults.set(newValue, forKey: "dailyPinTime")
            rescheduleDailyNotification()
        }
    }

    /// Empty means "every calendar"; 浮屏's 「只读你选的日历」.
    static var selectedCalendarTitles: [String] {
        get { defaults.stringArray(forKey: "selectedCalendars") ?? [] }
        set { defaults.set(newValue, forKey: "selectedCalendars") }
    }

    // MARK: - Import rejection

    /// Upper bound on stored reject keys. The set used to gain one permanent key
    /// per deleted event and never shrank, so after years it reached thousands of
    /// entries — bloating UserDefaults and making every import decode an ever
    /// larger array. Evicting the oldest is safe: the import filter only tests keys
    /// of *upcoming* events, and an evicted key belongs to a past event that is
    /// never re-fetched, so it can never be wrongly re-imported.
    static let maxRejectedKeys = 500

    /// Dedupe keys of event passes the user deleted. Without this, deleting a
    /// 节气 pass is pointless: the next silent import pulls it straight back
    /// from the calendar. Delete once = never auto-collected again.
    /// Exposed as a Set for O(1) membership tests on the import side; stored as an
    /// insertion-ordered array (oldest first) so eviction drops the oldest.
    static var rejectedImportKeys: Set<String> {
        Set(rejectedImportList)
    }

    private static var rejectedImportList: [String] {
        get { defaults.stringArray(forKey: "rejectedImports") ?? [] }
        set { defaults.set(newValue, forKey: "rejectedImports") }
    }

    /// One read-modify-write per batch: a multi-delete used to re-decode and
    /// re-serialize the whole set once per pass, which is quadratic in the
    /// number of passes removed. New keys are appended (repeats ignored, so
    /// re-deleting the same pass cannot churn the array), then the list is trimmed
    /// to the most recent `maxRejectedKeys`.
    static func rejectImportKeys(_ keys: [String]) {
        guard !keys.isEmpty else { return }
        var list = rejectedImportList
        let present = Set(list)
        var added = false
        for key in keys where !present.contains(key) {
            list.append(key)
            added = true
        }
        guard added else { return }
        if list.count > maxRejectedKeys {
            list.removeFirst(list.count - maxRejectedKeys)
        }
        rejectedImportList = list
    }

    static func isImportRejected(_ key: String) -> Bool {
        rejectedImportKeys.contains(key)
    }

    private static var defaultTime: Date {
        Calendar.current.date(bySettingHour: 7, minute: 30, second: 0, of: Date()) ?? Date()
    }

    // MARK: - Clipboard pickup (浮屏's 「复制的图片」)

    private static var lastPasteboardCount: Int {
        get { defaults.integer(forKey: "lastPasteboardCount") }
        set { defaults.set(newValue, forKey: "lastPasteboardCount") }
    }

    /// An image copied elsewhere since we last looked. Reading the pasteboard
    /// makes iOS show its paste notice once; that is the price of the channel
    /// and the explanation sheet says so.
    static func freshClipboardImage() -> Data? {
        let board = UIPasteboard.general
        guard clipboardEnabled, board.hasImages,
              board.changeCount != lastPasteboardCount else { return nil }
        lastPasteboardCount = board.changeCount
        guard let image = board.image else { return nil }
        return image.jpegData(compressionQuality: 0.9)
    }

    // MARK: - Auto pin

    /// The nearest un-pinned pass happening within 24 h — what 「回到喵卡自动钉」
    /// puts on the Lock Screen when the app comes forward.
    static func autoPinCandidate(in store: PassStore, now: Date = Date()) -> Pass? {
        let horizon = now.addingTimeInterval(24 * 3600)
        return store.activePasses
            .filter { pass in
                guard !pass.isPinned,
                      let event = pass.presentation.countdownEnd else { return false }
                return event > now && event <= horizon
            }
            .min {
                ($0.presentation.countdownEnd ?? .distantFuture)
                    < ($1.presentation.countdownEnd ?? .distantFuture)
            }
    }

    static func dailyPinDue(now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard dailyPinEnabled else { return false }
        if let done = defaults.object(forKey: "lastDailyPinDay") as? Date,
           calendar.isDate(done, inSameDayAs: now) {
            return false
        }
        let parts = calendar.dateComponents([.hour, .minute], from: dailyPinTime)
        let fire = calendar.date(bySettingHour: parts.hour ?? 7,
                                 minute: parts.minute ?? 30,
                                 second: 0,
                                 of: now) ?? now
        return now >= fire
    }

    static func markDailyPinDone(now: Date = Date()) {
        defaults.set(now, forKey: "lastDailyPinDay")
    }

    private static let dailyNotificationID = "daily-pin"

    /// Repeating local nudge at the chosen time. iOS will not let a free-signed
    /// app start a Live Activity from the background, so the notification is
    /// the bridge: tapping it opens 喵卡 and the foreground sync pins the pass.
    static func rescheduleDailyNotification() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [dailyNotificationID])
        guard dailyPinEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "喵卡 · 上锁屏时间到"
        content.body = "点开这条通知，今天的凭证会自动钉上锁屏。"
        content.sound = .default
        let parts = Calendar.current.dateComponents([.hour, .minute], from: dailyPinTime)
        var comps = DateComponents()
        comps.hour = parts.hour
        comps.minute = parts.minute
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
        center.add(UNNotificationRequest(identifier: dailyNotificationID,
                                         content: content,
                                         trigger: trigger))
    }
}
