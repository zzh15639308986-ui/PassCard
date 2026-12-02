import SwiftUI

/// 浮屏's shell is three bottom tabs — 凭证 / 朝夕 / 自动化 — and the user
/// asked for the same structure. Everything that used to hide in the list's
/// overflow menu (review calendar, automation hub) now has a home tab.
@MainActor
struct RootTabView: View {
    @State private var tab: Tab = .passes

    enum Tab: String {
        case passes, recap, automation
    }

    var body: some View {
        TabView(selection: $tab) {
            PassListView()
                .tabItem { Label("凭证", systemImage: "ticket") }
                .tag(Tab.passes)
            NavigationStack {
                PassHistoryView()
            }
            .tabItem { Label("朝夕", systemImage: "calendar") }
            .tag(Tab.recap)
            NavigationStack {
                PassAutomationView()
            }
            .tabItem { Label("自动化", systemImage: "bolt.badge.clock") }
            .tag(Tab.automation)
        }
    }
}
