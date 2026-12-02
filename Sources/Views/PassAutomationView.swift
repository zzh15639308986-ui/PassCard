import SwiftUI

/// 浮屏's third tab is a hub of collection channels: two manual ones
/// (share sheet, back-tap screenshot) and the automatic ones (SMS pickup
/// codes, calendar). 喵卡 mirrors the structure; each card explains its
/// setup and deep-links into the system app that owns it.
@MainActor
struct PassAutomationView: View {
    @EnvironmentObject private var store: PassStore
    @Environment(\.openURL) private var openURL
    @State private var explained: Channel?
    @State private var importing = false

    enum Channel: String, Identifiable {
        case share, backtap, sms, calendar
        var id: String { rawValue }
    }

    var body: some View {
        List {
            Section {
                Text("收集别处的凭证，随手交给喵卡。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("手动交进来") {
                channelCard(symbol: "square.and.arrow.up",
                            tint: .blue,
                            title: "分享菜单",
                            badge: "手动",
                            badgeTint: .gray,
                            detail: "在别的 App 里点分享，把图片加到喵卡。") {
                    explained = .share
                }
                channelCard(symbol: "hand.tap",
                            tint: .indigo,
                            title: "截屏钉到锁屏",
                            badge: "手动",
                            badgeTint: .gray,
                            detail: "轻点背面两下或按操作按钮，识别截图并钉到锁屏。") {
                    explained = .backtap
                }
            }
            Section("自动收进来") {
                channelCard(symbol: "message",
                            tint: .green,
                            title: "短信自动上锁屏",
                            badge: "自动",
                            badgeTint: .green,
                            detail: "取件短信来了，取件码自己出现在锁屏上。") {
                    explained = .sms
                }
                channelCard(symbol: "calendar.badge.plus",
                            tint: .orange,
                            title: "从日历/提醒事项导入",
                            badge: "手动",
                            badgeTint: .gray,
                            detail: importing ? "正在读取未来 14 天的日程…"
                                              : "把系统日历和提醒事项里未来 14 天的日程收进来。") {
                    guard !importing else { return }
                    importing = true
                    Task {
                        await store.importFromSystem()
                        importing = false
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("自动化")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $explained) { channel in
            explanationSheet(channel)
        }
        .alert("提示", isPresented: noteBinding) {
            Button("好", role: .cancel) {}
        } message: {
            Text(store.lastResultNote ?? "")
        }
        .alert("导入失败", isPresented: errorBinding) {
            Button("好", role: .cancel) {}
        } message: {
            Text(store.lastError ?? "")
        }
    }

    private func channelCard(symbol: String,
                             tint: Color,
                             title: String,
                             badge: String,
                             badgeTint: Color,
                             detail: String,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 38, height: 38)
                    .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(badge)
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(badgeTint.opacity(0.16), in: Capsule())
                            .foregroundStyle(badgeTint)
                    }
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func explanationSheet(_ channel: Channel) -> some View {
        NavigationStack {
            List {
                switch channel {
                case .share:
                    Section {
                        Text("分享菜单需要「分享扩展」把图片递进主程序，而两个进程之间共享数据必须靠 App Group——免费签名带不了 App Group，所以这条通道暂时做不了。")
                        Text("替代办法：在别的 App 里先把图片存到相册，回喵卡点右上角加号 → 从相册选择，效果一样，只多一步。")
                    } header: {
                        Text("为什么还没有")
                    }
                case .backtap:
                    Section("一次性设置") {
                        Text("1. 打开快捷指令 App，新建快捷指令，添加动作「喵卡 → 添加凭证」，把「识别后固定到锁屏」打开。")
                        Text("2. 系统设置 → 辅助功能 → 触控 → 轻点背面 → 选「轻点两下」→ 选刚建的快捷指令。")
                        Text("3. 之后在任意界面轻点背面两下：喵卡会打开相册让你选刚截的图，识别完自动钉上锁屏。")
                    }
                    Section {
                        Button("打开快捷指令") {
                            openURL(URL(string: "shortcuts://")!)
                        }
                    }
                case .sms:
                    Section("一次性设置") {
                        Text("1. 打开快捷指令 App → 自动化 → 新建自动化 → 选「信息」→ 发送者选「任何人」→ 立即运行。")
                        Text("2. 动作里添加「喵卡 → 识别短信文本」，把「信息内容」变量填进「短信内容」参数。")
                        Text("3. 之后取件短信一到，喵卡自动识别取件码并把卡片钉上锁屏，不用打开 App。")
                    }
                    Section {
                        Button("打开自动化创建") {
                            openURL(URL(string: "shortcuts://create-automation")!)
                        }
                    }
                case .calendar:
                    Section {
                        Text("读取需要系统日历和提醒事项的完整访问权限，弹窗里允许即可；导入的日程是本地副本，改系统日历不会同步过来。")
                    }
                }
            }
            .navigationTitle(title(of: channel))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { explained = nil }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func title(of channel: Channel) -> String {
        switch channel {
        case .share: return "分享菜单"
        case .backtap: return "截屏钉到锁屏"
        case .sms: return "短信自动上锁屏"
        case .calendar: return "日历导入"
        }
    }

    private var noteBinding: Binding<Bool> {
        Binding(get: { store.lastResultNote != nil },
                set: { if !$0 { store.lastResultNote = nil } })
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { store.lastError != nil },
                set: { if !$0 { store.lastError = nil } })
    }
}
