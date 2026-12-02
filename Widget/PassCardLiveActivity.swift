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
                    countdownView(context.state, alignment: .trailing)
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
                if let start = context.state.countdownStart, let end = context.state.countdownEnd {
                    Text(timerInterval: start...end, countsDown: true, showsHours: true)
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                } else {
                    Text(context.state.primary)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            } minimal: {
                Image(systemName: context.state.symbolName)
                    .font(.system(size: 14, weight: .semibold))
            }
        }
    }

    /// 浮屏 tints each card by pass type instead of one flat colour; the tint
    /// rides in the attributes because Color itself is not Codable.
    /// Height budget is tight: a tall card pushes notifications — and with
    /// them the clock — off the Lock Screen, so only one action row is kept
    /// and the trip-duration line was dropped.
    private func lockScreenView(_ context: ActivityViewContext<PassActivityAttributes>) -> some View {
        let state = context.state
        let type = PassType(rawValue: context.attributes.typeRaw) ?? .unknown
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: state.symbolName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(.white.opacity(0.22), in: RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 1) {
                    Text(state.isRoute ? "\(state.primary) · \(context.attributes.kindLabel)" : state.title)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)

                    if state.isRoute {
                        routeLine(state)
                            .padding(.top, 1)
                    } else {
                        Text(state.primary)
                            .font(.title3.weight(.bold).monospacedDigit())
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

                Spacer(minLength: 6)

                countdownView(state, alignment: .trailing)
            }
            actionButtons(context)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .activityBackgroundTint(type.tint)
        .activitySystemActionForegroundColor(.white)
    }

    /// 浮屏 puts actions right on the Lock Screen card. With no App Group the
    /// button rides on an openAppWhenRun intent: the card disappears
    /// immediately (ActivityKit state is system-wide) and the app records the
    /// completion when it comes up.
    private func actionButtons(_ context: ActivityViewContext<PassActivityAttributes>) -> some View {
        let passID = context.attributes.passID.uuidString
        return HStack(spacing: 8) {
            Button(intent: CompletePassIntent(passID: passID)) {
                pill("完成", "checkmark.circle.fill")
            }
            // OpenURLIntent is iOS 18+; on a 17 device the card simply has no
            // navigate pill.
            if #available(iOSApplicationExtension 18.0, *),
               let destination = context.state.destination,
               let url = PassMapsLink.navigationURL(destination: destination) {
                Button(intent: OpenURLIntent(url)) {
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
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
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

    @ViewBuilder
    private func countdownView(_ state: PassActivityAttributes.ContentState,
                               alignment: HorizontalAlignment) -> some View {
        if let start = state.countdownStart, let end = state.countdownEnd {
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
