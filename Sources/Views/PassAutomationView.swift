import SwiftUI

/// 浮屏's third tab is a hub of collection channels. 喵卡 mirrors the
/// structure and splits it in two segments: 收集 (getting passes in) and
/// 取用 (getting them onto the Lock Screen automatically). Each card
/// explains its setup and deep-links into the system app that owns it.
@MainActor
struct PassAutomationView: View {
    @EnvironmentObject private var store: PassStore
    @Environment(\.openURL) private var openURL
    @State private var explained: Channel?
    @State private var segment: Segment = .collect
    @State private var importing = false

    enum Segment: String, CaseIterable {
        case collect = "收集"
        case use = "取用"
    }

    enum Channel: String, Identifiable {
        case share, backtap, clipboard, sms, calendar
        case autopin, dailypin, shortcutspass
        var id: String { rawValue }
    }

    var body: some View {
        List {
            Section {
                Picker("分区", selection: $segment) {
                    ForEach(Segment.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            }

            if segment == .collect {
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
                    channelCard(symbol: "doc.on.clipboard",
                                tint: .teal,
                                title: "复制的图片",
                                badge: "手动",
                                badgeTint: .gray,
                                detail: AutoCollect.clipboardEnabled
                                    ? "复制一张凭证截图，回到喵卡就会问你要不要识别。"
                                    : "已关闭。打开后复制的截图会在回到喵卡时提示识别。") {
                        explained = .clipboard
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
                                title: "日历与提醒事项",
                                badge: "自动",
                                badgeTint: .green,
                                detail: importing
                                    ? "正在读取未来 14 天的日程…"
                                    : "未来 14 天的日程自动收进来，提醒事项导入后自动勾掉；点这里立即导一次。") {
                        guard !importing else { return }
                        explained = .calendar
                    }
                }
            } else {
                Section {
                    Text("凭证收进来之后，让它们自己上锁屏。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("自动上锁屏") {
                    channelCard(symbol: "pin.fill",
                                tint: .pink,
                                title: "回到喵卡自动钉",
                                badge: "自动",
                                badgeTint: .green,
                                detail: AutoCollect.autoPinOnReturnEnabled
                                    ? "每次打开喵卡，24 小时内最近的一张自动钉上锁屏。"
                                    : "已关闭。打开后每次回到喵卡自动钉最近的一张。") {
                        explained = .autopin
                    }
                    channelCard(symbol: "clock.badge.checkmark",
                                tint: .purple,
                                title: "每天定时上锁屏",
                                badge: "自动",
                                badgeTint: .green,
                                detail: AutoCollect.dailyPinEnabled
                                    ? "每天 \(timeLabel) 提醒你一下，点开通知当天的凭证自动上锁屏。"
                                    : "已关闭。打开后每天固定时间把当天的凭证钉上锁屏。") {
                        explained = .dailypin
                    }
                    channelCard(symbol: "wand.and.stars",
                                tint: .cyan,
                                title: "在快捷指令里用凭证",
                                badge: "手动",
                                badgeTint: .gray,
                                detail: "快捷指令可以取「今天的凭证」的标题和编号，接到别的工作流里。") {
                        explained = .shortcutspass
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

    private var timeLabel: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: AutoCollect.dailyPinTime)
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
                        Text("3. 之后在任意界面先系统截屏（电源+音量键），再轻点背面两下：喵卡会自动取「最近一张截图」识别、钉上锁屏。第一次会弹一次相册授权；没截图或没授权才退回让你手动选图。")
                    }
                    Section {
                        Button("打开快捷指令") {
                            openURL(URL(string: "shortcuts://")!)
                        }
                    }
                case .clipboard:
                    Section {
                        Toggle("复制的图片提示识别", isOn: clipboardBinding)
                    } footer: {
                        Text("打开后：在别的 App 里复制一张凭证截图，回到喵卡会弹出「检测到复制的图片」，点「识别这张」就走识别流程。系统会显示一次「喵卡粘贴自…」的提示，这是 iOS 的规定动作，关不掉。")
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
                        Toggle("打开喵卡时静默收日程", isOn: systemImportBinding)
                        Button("立即导一次") {
                            explained = nil
                            importing = true
                            Task {
                                await store.importFromSystem()
                                importing = false
                            }
                        }
                    } header: {
                        Text("自动收集")
                    } footer: {
                        Text("静默收集只在你给过日历/提醒事项完整访问权限后才生效，不会突然弹权限框。提醒事项变成凭证后，原来那条提醒会被自动勾掉。想只收某几个日历，去「凭证页右上角菜单 → 设置 → 自动化 → 只收这些日历」里挑。")
                    }
                case .autopin:
                    Section {
                        Toggle("回到喵卡自动钉", isOn: autoPinBinding)
                    } footer: {
                        Text("浮屏靠地理围栏在「到达时」上锁屏，但 iOS 不允许 App 在后台启动实时活动，所以喵卡换成等效做法：每次回到喵卡，把 24 小时内最近开始的一张自动钉上锁屏。")
                    }
                case .dailypin:
                    Section {
                        Toggle("每天定时上锁屏", isOn: dailyPinBinding)
                        DatePicker("时间", selection: dailyPinTimeBinding,
                                   displayedComponents: .hourAndMinute)
                    } footer: {
                        Text("到点会收到一条本地通知，点它打开喵卡，当天最近的一张凭证就自动钉上锁屏。iOS 的限制：锁屏卡片没法在 App 完全没打开时自己冒出来，所以需要这一下点击。")
                    }
                case .shortcutspass:
                    Section {
                        Text("快捷指令 App 里搜动作「喵卡 → 获取今天的凭证」：它返回今天（或最近）一张凭证的标题、编号和摘要，可以接到别的工作流里，比如早上自动把取餐码发到微信文件传输助手。")
                        Text("这个动作会顺带打开喵卡——iOS 不允许后台动作读 App 自己的数据文件，这是免费签名下的唯一路径。")
                    }
                    Section {
                        Button("打开快捷指令") {
                            openURL(URL(string: "shortcuts://")!)
                        }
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
        case .clipboard: return "复制的图片"
        case .sms: return "短信自动上锁屏"
        case .calendar: return "日历与提醒事项"
        case .autopin: return "回到喵卡自动钉"
        case .dailypin: return "每天定时上锁屏"
        case .shortcutspass: return "在快捷指令里用凭证"
        }
    }

    // Bindings straight onto AutoCollect so a toggle change reschedules the
    // daily notification immediately (its setters do that).
    private var clipboardBinding: Binding<Bool> {
        Binding(get: { AutoCollect.clipboardEnabled },
                set: { AutoCollect.clipboardEnabled = $0 })
    }

    private var systemImportBinding: Binding<Bool> {
        Binding(get: { AutoCollect.systemImportEnabled },
                set: { AutoCollect.systemImportEnabled = $0 })
    }

    private var autoPinBinding: Binding<Bool> {
        Binding(get: { AutoCollect.autoPinOnReturnEnabled },
                set: { AutoCollect.autoPinOnReturnEnabled = $0 })
    }

    private var dailyPinBinding: Binding<Bool> {
        Binding(get: { AutoCollect.dailyPinEnabled },
                set: { AutoCollect.dailyPinEnabled = $0 })
    }

    private var dailyPinTimeBinding: Binding<Date> {
        Binding(get: { AutoCollect.dailyPinTime },
                set: { AutoCollect.dailyPinTime = $0 })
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
