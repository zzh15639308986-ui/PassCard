import SwiftUI

@MainActor
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var serverText = AppSettings.shared.serverURLString
    @State private var tokenText = AppSettings.shared.serverToken
    @State private var navigationApp = AppSettings.shared.navigationApp
    @State private var testState: TestState = .idle
    /// Bumped when the view re-appears (e.g. popping back from the calendar
    /// picker) so the "只收这些日历" count is not stale.
    @State private var calendarVersion = 0

    private enum TestState {
        case idle
        case testing
        case ok(String)
        case failed(String)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("http://192.168.1.20:8787", text: $serverText)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: serverText) { _, newValue in
                            AppSettings.shared.serverURLString = newValue
                            if case .ok = testState { testState = .idle }
                        }

                    SecureField("访问令牌（后端没设就留空）", text: $tokenText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: tokenText) { _, newValue in
                            AppSettings.shared.serverToken = newValue
                            if case .ok = testState { testState = .idle }
                        }

                    Button {
                        testConnection()
                    } label: {
                        HStack {
                            Text("测试连接")
                            Spacer()
                            switch testState {
                            case .idle: EmptyView()
                            case .testing: ProgressView()
                            case .ok: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                            }
                        }
                    }
                    .disabled(isTesting)
                } header: {
                    Text("后端地址")
                } footer: {
                    statusFooter
                }

                Section("自动化") {
                    Toggle("复制的图片提示识别", isOn: clipboardBinding)
                    Toggle("静默收日历/提醒事项", isOn: systemImportBinding)
                    Toggle("回到喵卡自动钉上锁屏", isOn: autoPinBinding)
                    NavigationLink {
                        CalendarPickerView()
                    } label: {
                        LabeledContent("只收这些日历", value: calendarSummary)
                    }
                }

                Section("导航") {
                    Picker("导航应用", selection: $navigationApp) {
                        ForEach(NavigationApp.allCases.filter(\.isInstalled)) { app in
                            Text(app.label).tag(app)
                        }
                    }
                    .onChange(of: navigationApp) { _, newValue in
                        AppSettings.shared.navigationApp = newValue
                    }
                    Text("点锁屏卡片的「导航」时用这个 App。高德/百度/QQ 地图需要先查到目的地的经纬度，查不到会自动退回 Apple 地图。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("锁屏卡片") {
                    LabeledContent("实时活动") {
                        if LiveActivityController.isSupported {
                            Text("已开启").foregroundStyle(.green)
                        } else {
                            Text("未开启").foregroundStyle(.red)
                        }
                    }
                    if !LiveActivityController.isSupported {
                        Text("到「设置 → 喵卡 → 实时活动」打开，否则固定到锁屏不会生效。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("截图去哪了") {
                    Text("你选的截图会发送到上面填的这个后端，由后端调用多模态模型识别，App 本身不保存模型密钥，也不直接连模型厂商。")
                    Text("识别结果只存在这台手机的 App 目录里。删除凭证不会删除原始截图。")
                }

                Section("关于") {
                    LabeledContent("版本", value: "0.1.0")
                    Text("目前支持：取餐码、快递取件码、火车票、机票、电影票、演出票、打车订单、兑换券、订阅账单。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { calendarVersion += 1 }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private var isTesting: Bool {
        if case .testing = testState { return true }
        return false
    }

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

    private var calendarSummary: String {
        _ = calendarVersion
        return AutoCollect.selectedCalendarTitles.isEmpty
            ? "全部"
            : "\(AutoCollect.selectedCalendarTitles.count) 个"
    }

    @ViewBuilder
    private var statusFooter: some View {
        switch testState {
        case .idle:
            Text("填后端的地址：自己电脑上跑就填局域网 IP，云上部署就填 https 公网地址；令牌要和后端的 PASSCARD_TOKEN 一致，后端没设就留空。")
        case .testing:
            Text("正在连接…")
        case .ok(let model):
            Text("连上了。模型：\(model)")
        case .failed(let message):
            Text(message)
        }
    }

    private func testConnection() {
        AppSettings.shared.serverURLString = serverText
        guard let url = AppSettings.shared.serverURL else {
            testState = .failed("地址格式不对，应该像 http://192.168.1.20:8787")
            return
        }
        testState = .testing
        Task {
            do {
                let model = try await RecognitionClient(baseURL: url, timeout: 15,
                                                        token: AppSettings.shared.serverToken).checkHealth()
                testState = .ok(model)
            } catch {
                testState = .failed(error.localizedDescription)
            }
        }
    }
}

/// 浮屏's read-only calendar selection: tick which system calendars the
/// silent import collects from. Empty selection = all calendars.
@MainActor
struct CalendarPickerView: View {
    @State private var titles: [String] = []
    @State private var selected: Set<String> = Set(AutoCollect.selectedCalendarTitles)

    var body: some View {
        List {
            Section {
                Button {
                    selected = []
                    AutoCollect.selectedCalendarTitles = []
                } label: {
                    HStack {
                        Text("全部日历")
                        Spacer()
                        if selected.isEmpty {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }
            }
            if titles.isEmpty {
                Section {
                    Text("还没拿到日历访问权限。先在「自动化」页点一次「日历与提醒事项 → 立即导一次」，允许完整访问后回来挑。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                Section("按日历挑") {
                    ForEach(titles, id: \.self) { title in
                        Button {
                            if selected.contains(title) {
                                selected.remove(title)
                            } else {
                                selected.insert(title)
                            }
                            AutoCollect.selectedCalendarTitles = Array(selected)
                        } label: {
                            HStack {
                                Text(title)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if selected.contains(title) {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("只收这些日历")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { titles = PassEventKit.calendarTitles() }
    }
}
