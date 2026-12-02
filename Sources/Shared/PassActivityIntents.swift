import ActivityKit
import AppIntents
import Foundation

/// Lock Screen buttons need to mutate the store, but there is no App Group
/// (free signing), so the widget process cannot reach the app's storage.
/// The intents therefore run with `openAppWhenRun`: perform() executes in the
/// app process, drops a flag into its UserDefaults, and the list screen
/// consumes it on activation. Ending the activity itself works from either
/// process because ActivityKit state lives in the system.
enum PassLiveActivityFlags {
    private static let completeKey = "pendingCompletePass"
    private static let navigateKey = "pendingNavigationURL"

    static func queueComplete(passID: String) {
        UserDefaults.standard.set(passID, forKey: completeKey)
    }

    static func consumeComplete() -> UUID? {
        guard let raw = UserDefaults.standard.string(forKey: completeKey) else { return nil }
        UserDefaults.standard.removeObject(forKey: completeKey)
        return UUID(uuidString: raw)
    }

    static func queueNavigation(destination: String) {
        UserDefaults.standard.set(destination, forKey: navigateKey)
    }

    static func consumeNavigation() -> String? {
        guard let raw = UserDefaults.standard.string(forKey: navigateKey) else { return nil }
        UserDefaults.standard.removeObject(forKey: navigateKey)
        return raw
    }
}

struct CompletePassIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "完成凭证"
    static var openAppWhenRun: Bool = true

    @Parameter(title: "凭证 ID")
    var passID: String

    init() { passID = "" }
    init(passID: String) { self.passID = passID }

    func perform() async throws -> some IntentResult {
        if let uuid = UUID(uuidString: passID) {
            for activity in Activity<PassActivityAttributes>.activities
            where activity.attributes.passID == uuid {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        PassLiveActivityFlags.queueComplete(passID: passID)
        return .result()
    }
}

/// The system OpenURLIntent silently does nothing as a Live Activity button,
/// so navigation rides the same openAppWhenRun path as 完成: the intent only
/// queues the destination, and the app opens Apple Maps once it is up.
struct NavigatePassIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "导航到地点"
    static var openAppWhenRun: Bool = true

    @Parameter(title: "目的地")
    var destination: String

    init() { destination = "" }
    init(destination: String) { self.destination = destination }

    func perform() async throws -> some IntentResult {
        PassLiveActivityFlags.queueNavigation(destination: destination)
        return .result()
    }
}

enum PassMapsLink {
    /// Apple Maps is the only navigation target that needs no third-party SDK
    /// or API key; daddr accepts a plain place name.
    static func navigationURL(destination: String) -> URL? {
        guard !destination.isEmpty,
              let encoded = destination.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
        else { return nil }
        return URL(string: "http://maps.apple.com/?daddr=\(encoded)")
    }
}
