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
    static var description = IntentDescription("打开喵卡，直接开始拍照或从相册识别一张凭证。")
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
    }
}
