import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

struct PassCardLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PassActivityAttributes.self) { context in
            lockScreenView(context)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.title)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Label(context.attributes.kindLabel, systemImage: context.state.symbolName)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    countdownView(context.state, alignment: .trailing, isOver: isOver(context))
                }
                DynamicIslandExpandedRegion(.center) {
                    if context.state.isRoute {
                        VStack(spacing: 2) {
                            routeLine(context.state)
                            Text(context.state.primary)
                                .font(.title3.weight(.bold).monospacedDigit())
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                        }
                    } else {
                        Text(context.state.primary)
                            .font(.title3.weight(.bold).monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if !context.state.secondary.isEmpty {
                        Text(context.state.secondary)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            } compactLeading: {
                Image(systemName: context.state.symbolName)
                    .font(.system(size: 14, weight: .semibold))
            } compactTrailing: {
                if isOver(context) {
                    Text("已过期")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: 62)
                } else if let start = context.state.countdownStart, let end = context.state.countdownEnd {
                    // 「54:36:12」这种带秒的倒计时比灵动岛的紧凑位宽，系统会
                    // 把岛拉成整条横幅；限宽缩放后岛保持正常大小。
                    Text(timerInterval: start...end, countsDown: true, showsHours: true)
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .frame(maxWidth: 62)
                } else {
                    Text(context.state.primary)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: 72)
                }
            } minimal: {
                Image(systemName: context.state.symbolName)
                    .font(.system(size: 14, weight: .semibold))
            }
        }
    }

    /// 浮屏 tints each card by pass type instead of one flat colour; the tint
    /// rides in the attributes because Color itself is not Codable.
    private func lockScreenView(_ context: ActivityViewContext<PassActivityAttributes>) -> some View {
        let state = context.state
        let type = PassType(rawValue: context.attributes.typeRaw) ?? .unknown
        let brand = PassBrand.byAsset(state.brand) ?? PassBrand.match(state.brand)
        let over = isOver(context)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                if let brand, let image = brand.image {
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: 42, height: 42)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                } else {
                    Image(systemName: state.symbolName)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                        .background(.white.opacity(0.22), in: RoundedRectangle(cornerRadius: 12))
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(state.isRoute ? "\(state.primary) · \(context.attributes.kindLabel)" : state.title)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)

                    if state.isRoute {
                        routeLine(state)
                            .padding(.top, 1)
                        if let duration = state.durationText {
                            Text("全程 \(duration)")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.75))
                        }
                    } else {
                        Text(state.primary)
                            .font(.title2.weight(.bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.55)
                    }

                    if !state.secondary.isEmpty {
                        Text(state.secondary)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                countdownView(state, alignment: .trailing, isOver: over)
            }
            actionButtons(context)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        // 时间已过后整张锁屏卡褪成中性灰，和仍在倒计时的彩色卡区分开；
        // 品牌命中时彩色卡跟着品牌色走，否则保持类型色。
        .activityBackgroundTint(over ? Color(white: 0.30) : (brand?.tint ?? type.tint))
        .activitySystemActionForegroundColor(.white)
    }

    /// 浮屏 puts actions right on the Lock Screen card. With no App Group the
    /// buttons ride on openAppWhenRun intents: the card disappears immediately
    /// (ActivityKit state is system-wide) and the app records the completion
    /// when it comes up.
    private func actionButtons(_ context: ActivityViewContext<PassActivityAttributes>) -> some View {
        let passID = context.attributes.passID.uuidString
        return HStack(spacing: 8) {
            Button(intent: CompletePassIntent(passID: passID)) {
                pill("完成", "checkmark.circle.fill")
            }
            // OpenURLIntent does nothing as a Live Activity button; this
            // custom intent brings the app up, and the app opens Maps.
            if let destination = context.state.destination,
               PassMapsLink.navigationURL(destination: destination) != nil {
                Button(intent: NavigatePassIntent(destination: destination)) {
                    pill("导航", "arrow.triangle.turn.up.right.diamond.fill")
                }
            }
            Spacer(minLength: 0)
        }
        .buttonStyle(.plain)
    }

    private func pill(_ text: String, _ symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.white.opacity(0.22), in: Capsule())
    }

    /// 上海虹桥 14:30 → 19:28 北京南 — 浮屏's rail/air card reads as a route,
    /// not as a title line.
    private func routeLine(_ state: PassActivityAttributes.ContentState) -> some View {
        HStack(spacing: 5) {
            if let origin = state.origin {
                Text(origin)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
            }
            Text(state.originTime ?? "--:--")
                .font(.footnote.weight(.bold).monospacedDigit())
            Image(systemName: "arrow.right")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white.opacity(0.7))
            Text(state.destinationTime ?? "--:--")
                .font(.footnote.weight(.bold).monospacedDigit())
            if let destination = state.destination {
                Text(destination)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
            }
        }
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    /// An activity is "over" once its event time has passed (the live countdown
    /// has nothing left to count and would just freeze at 00:00:00), or once the
    /// system flags it stale for lack of updates. Either way the running timer
    /// is a lie, so the card drops to a muted 已过期 state instead.
    private func isOver(_ context: ActivityViewContext<PassActivityAttributes>) -> Bool {
        if context.isStale { return true }
        if let end = context.state.countdownEnd { return end <= Date() }
        return false
    }

    @ViewBuilder
    private func countdownView(_ state: PassActivityAttributes.ContentState,
                               alignment: HorizontalAlignment,
                               isOver: Bool) -> some View {
        if isOver {
            VStack(alignment: alignment, spacing: 2) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                Text("已过期")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
        } else if let start = state.countdownStart, let end = state.countdownEnd {
            VStack(alignment: alignment, spacing: 1) {
                if let verb = state.countdownVerb {
                    Text("距\(verb)")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.7))
                }
                Text(timerInterval: start...end, countsDown: true, showsHours: true)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .multilineTextAlignment(alignment == .trailing ? .trailing : .leading)
            }
        } else {
            EmptyView()
        }
    }
}
