import AppIntents
import Foundation

/// Bridge between Shortcuts and the UI: the intent records what should happen,
/// the list screen consumes it when it comes (back) to the foreground.
enum PendingAppAction {
    private static let key = "pendingAddAction"

    static func requestAdd() {
        UserDefaults.standard.set(true, forKey: key)
    }

    static func consumeAdd() -> Bool {
        guard UserDefaults.standard.bool(forKey: key) else { return false }
        UserDefaults.standard.removeObject(forKey: key)
        return true
    }
}

struct AddPassIntent: AppIntent {
    static var title: LocalizedStringResource = "添加凭证"
    static var description = IntentDescription("打开喵卡，直接开始拍照或从相册识别一张凭证。")
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        PendingAppAction.requestAdd()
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
    }
}
