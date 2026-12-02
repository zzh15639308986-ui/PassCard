import SwiftUI

/// Shared tab selection so a page (e.g. 朝夕's empty-day button) can jump to
/// another tab. Lives in the environment.
@MainActor
final class TabModel: ObservableObject {
    enum Tab: String, CaseIterable {
        case passes, recap, automation
    }

    @Published var tab: Tab = .passes
}

/// 浮屏's shell is three bottom tabs — 凭证 / 朝夕 / 自动化 — rendered as a
/// floating capsule bar instead of the system tab bar. All three pages stay
/// mounted so switching tabs never loses scroll position or @State.
@MainActor
struct RootTabView: View {
    @StateObject private var model = TabModel()

    var body: some View {
        ZStack {
            pane(.passes) { PassListView() }
            pane(.recap) { NavigationStack { PassHistoryView() } }
            pane(.automation) { NavigationStack { PassAutomationView() } }
        }
        .environmentObject(model)
        .safeAreaInset(edge: .bottom, spacing: 0) { tabBar }
    }

    private func pane(_ tab: TabModel.Tab,
                      @ViewBuilder _ content: () -> some View) -> some View {
        content()
            .opacity(model.tab == tab ? 1 : 0)
            .allowsHitTesting(model.tab == tab)
            .accessibilityHidden(model.tab != tab)
    }

    private var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(TabModel.Tab.allCases, id: \.rawValue) { tab in
                Button {
                    withAnimation(.snappy(duration: 0.2)) { model.tab = tab }
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: symbol(tab))
                            .font(.system(size: 17, weight: .semibold))
                        Text(label(tab))
                            .font(.caption2.weight(.medium))
                    }
                    .foregroundStyle(model.tab == tab ? Color.accentColor : Color.primary)
                    .frame(width: 88, height: 48)
                    .background(model.tab == tab ? Color.primary.opacity(0.07) : .clear,
                                in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(5)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 8)
    }

    private func label(_ tab: TabModel.Tab) -> String {
        switch tab {
        case .passes: return "凭证"
        case .recap: return "朝夕"
        case .automation: return "自动化"
        }
    }

    private func symbol(_ tab: TabModel.Tab) -> String {
        switch tab {
        case .passes: return "ticket"
        // 朝夕是「这一天」的问候页，日出比日历更贴切。
        case .recap: return "sunrise"
        case .automation: return "bolt.badge.clock"
        }
    }
}
