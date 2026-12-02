import ActivityKit
import Foundation

/// Everything the Lock Screen and Dynamic Island need, carried in the activity
/// payload itself so the widget extension does not need shared storage.
struct PassActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var primary: String
        var secondary: String
        var symbolName: String
        var countdownVerb: String?
        var countdownStart: Date?
        var countdownEnd: Date?
        /// Route layout (rail/air): station or airport names plus clock times,
        /// so the Lock Screen card can read like 浮屏's instead of a flat row.
        var origin: String?
        var destination: String?
        var originTime: String?
        var destinationTime: String?
        var durationText: String?
        /// 识别出的品牌名，widget 侧用它换真实品牌图标和品牌色。
        /// Optional so activities created before brands existed still decode.
        var brand: String?

        var isRoute: Bool { originTime != nil || destinationTime != nil }
    }

    var passID: UUID
    var kindLabel: String
    /// PassType.rawValue as a plain string — Color is not Codable, so the
    /// widget rebuilds the tint from the type instead.
    var typeRaw: String
}
