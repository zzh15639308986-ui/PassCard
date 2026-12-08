import AppIntents
import Foundation

/// Bridge between Shortcuts and the UI: the intent records what should happen,
/// the list screen consumes it when it comes (back) to the foreground.
enum PendingAppAction {
    private static let addKey = "pendingAddAction"
    private static let pinKey = "pendingAutoPin"
    private static let textKey = "pendingTextRecognition"

    static func requestAdd(autoPin: Bool = false) {
        UserDefaults.standard.set(true, forKey: addKey)
        UserDefaults.standard.set(autoPin, forKey: pinKey)
    }

    static func consumeAdd() -> Bool {
        guard UserDefaults.standard.bool(forKey: addKey) else { return false }
        UserDefaults.standard.removeObject(forKey: addKey)
        return true
    }

    static func consumeAutoPin() -> Bool {
        guard UserDefaults.standard.bool(forKey: pinKey) else { return false }
        UserDefaults.standard.removeObject(forKey: pinKey)
        return true
    }

    static func requestTextRecognition(_ text: String) {
        UserDefaults.standard.set(text, forKey: textKey)
    }

    static func consumeText() -> String? {
        guard let text = UserDefaults.standard.string(forKey: textKey) else { return nil }
        UserDefaults.standard.removeObject(forKey: textKey)
        return text
    }
}

struct AddPassIntent: AppIntent {
    static var title: LocalizedStringResource = "添加凭证"
    static var description = IntentDescription("打开喵卡，自动取最近一张系统截图识别成凭证；取不到再回退到拍照/相册选择。")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "识别后固定到锁屏", default: false)
    var autoPin: Bool

    init() { autoPin = false }

    func perform() async throws -> some IntentResult {
        PendingAppAction.requestAdd(autoPin: autoPin)
        return .result()
    }
}

/// 浮屏's 「短信自动上锁屏」 rides on a Shortcuts automation: message received
/// → this intent with the message body. The text is rendered into a plain
/// image and pushed through the same screenshot pipeline, so the backend
/// needs no text endpoint.
struct RecognizeTextIntent: AppIntent {
    static var title: LocalizedStringResource = "识别短信文本"
    static var description = IntentDescription("把取件码短信的文字识别成凭证并固定到锁屏。配合快捷指令自动化「收到信息时」使用。")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "短信内容")
    var text: String

    init() { text = "" }
    init(text: String) { self.text = text }

    func perform() async throws -> some IntentResult {
        guard !text.isEmpty else { return .result() }
        PendingAppAction.requestTextRecognition(text)
        return .result()
    }
}

/// 浮屏's 「在快捷指令里用凭证」: hand today's pass to Shortcuts as variables.
/// openAppWhenRun is on purpose — with no App Group a background intent
/// process cannot read the app's store file, so the app opens once and the
/// values travel back through the intent result.
struct GetTodayPassIntent: AppIntent {
    static var title: LocalizedStringResource = "获取今天的凭证"
    static var description = IntentDescription("把今天（没有则最近一张）凭证的标题、编号和时间交给快捷指令当变量用。")
    static var openAppWhenRun: Bool = true

    struct Result: IntentResult {
        // Xcode 26's SDK no longer synthesizes this; the note on the failed
        // build named it explicitly.
        var value: Never? { nil }

        @Parameter(title: "标题") var title: String
        @Parameter(title: "编号") var code: String
        @Parameter(title: "摘要") var summary: String

        // The memberwise init would demand IntentParameter<String> arguments;
        // assigning through the wrappers is the pattern the input intents use.
        init(title: String, code: String, summary: String) {
            self.title = title
            self.code = code
            self.summary = summary
        }
    }

    func perform() async throws -> Result {
        await MainActor.run {
            guard let pass = PassShortcutSummary.pick(in: PassStore.shared) else {
                return Result(title: "", code: "", summary: "今天没有凭证。")
            }
            let parts = PassShortcutSummary.lines(for: pass)
            return Result(title: parts.title, code: parts.code, summary: parts.summary)
        }
    }
}

enum PassShortcutSummary {
    /// Today's event first, otherwise the nearest upcoming pass.
    @MainActor
    static func pick(in store: PassStore, now: Date = Date()) -> Pass? {
        let calendar = Calendar.current
        if let today = store.activePasses.first(where: { pass in
            guard let event = pass.presentation.countdownEnd else { return false }
            return calendar.isDate(event, inSameDayAs: now)
        }) {
            return today
        }
        return store.activePasses
            .filter { ($0.presentation.countdownEnd ?? .distantPast) > now }
            .min {
                ($0.presentation.countdownEnd ?? .distantFuture)
                    < ($1.presentation.countdownEnd ?? .distantFuture)
            }
    }

    static func lines(for pass: Pass) -> (title: String, code: String, summary: String) {
        let presentation = pass.presentation
        var summary = "\(presentation.title)：\(presentation.primary)"
        if !presentation.secondary.isEmpty {
            summary += "（\(presentation.secondary)）"
        }
        if let event = presentation.countdownEnd {
            summary += "，\(presentation.countdownLabel ?? "开始")\(PassFormatter.dateTime(event))"
        }
        return (presentation.title, presentation.primary, summary)
    }
}

/// 浮屏 supports Shortcuts; this is the minimal useful surface — one tap in
/// the Shortcuts app (or via Back Tap / Action Button) lands straight in the
/// add flow.
struct PassAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddPassIntent(),
            phrases: [
                "用\(.applicationName)添加凭证",
                "打开\(.applicationName)识别截图",
            ],
            shortTitle: "添加凭证",
            systemImageName: "plus.circle")
        AppShortcut(
            intent: RecognizeTextIntent(),
            phrases: [
                "用\(.applicationName)识别短信",
            ],
            shortTitle: "识别短信文本",
            systemImageName: "text.bubble")
        AppShortcut(
            intent: GetTodayPassIntent(),
            phrases: [
                "用\(.applicationName)取今天的凭证",
            ],
            shortTitle: "获取今天的凭证",
            systemImageName: "ticket")
    }
}
