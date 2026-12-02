import PhotosUI
import SwiftUI

@MainActor
struct PassListView: View {
    @EnvironmentObject private var store: PassStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var pickerItem: PhotosPickerItem?
    @State private var showSettings = false
    @State private var showAddOptions = false
    @State private var showCamera = false
    @State private var showPhotoPicker = false
    @State private var showHistory = false
    @State private var searchText = ""
    @State private var detailItem: PassDetailItem?

    var body: some View {
        NavigationStack {
            Group {
                if store.passes.isEmpty {
                    EmptyPassesView()
                } else if filteredPasses.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else {
                    passList
                }
            }
            .navigationTitle("凭证")
            .navigationDestination(isPresented: $showHistory) {
                PassHistoryView()
            }
            .searchable(text: $searchText, prompt: "搜索品牌、车次、地点、编号")
            .sheet(item: $detailItem) { item in
                NavigationStack {
                    PassDetailView(passId: item.id)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("关闭") { detailItem = nil }
                            }
                        }
                }
                // 浮屏's glass lift: the detail rises from the bottom and the
                // list behind it stays tappable.
                .presentationDetents([.medium, .large])
                .presentationCornerRadius(28)
                .presentationDragIndicator(.visible)
                .presentationBackgroundInteraction(.enabled(upThrough: .large))
            }
            .toolbar { toolbar }
            .onAppear {
                if PendingAppAction.consumeAdd() { showAddOptions = true }
                consumeActivityFlags()
            }
            .onChange(of: scenePhase) { _, phase in
                // The Shortcuts intent may fire while the app is already open.
                if phase == .active {
                    if PendingAppAction.consumeAdd() { showAddOptions = true }
                    consumeActivityFlags()
                }
            }
            .overlay {
                if store.isRecognizing {
                    RecognizingOverlay(message: store.progressMessage,
                                       startedAt: store.recognitionStartedAt ?? .now)
                }
            }
            .alert("识别失败", isPresented: errorBinding) {
                Button("好", role: .cancel) {}
            } message: {
                Text(store.lastError ?? "")
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .confirmationDialog("添加凭证", isPresented: $showAddOptions, titleVisibility: .visible) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("拍照识别") { showCamera = true }
            }
            Button("从相册选择") { showPhotoPicker = true }
            Button("取消", role: .cancel) {}
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraCaptureView(
                onCapture: { data in
                    showCamera = false
                    Task { await store.recognize(imageData: data) }
                },
                onCancel: { showCamera = false })
                .ignoresSafeArea()
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $pickerItem, matching: .images)
        .onChange(of: pickerItem) { _, newValue in
            guard let item = newValue else { return }
            pickerItem = nil
            Task { await load(item) }
        }
        .alert("提示", isPresented: noteBinding) {
            Button("好", role: .cancel) {}
        } message: {
            Text(store.lastResultNote ?? "")
        }
    }

    private var filteredPasses: [Pass] {
        PassSearch.filter(store.passes, query: searchText)
    }

    private var passList: some View {
        let active = filteredPasses.filter { !$0.isCompleted }
        let completed = filteredPasses.filter(\.isCompleted)
        let today = active.filter { PassBuckets.bucket(for: $0) == .today }
        let anytime = active.filter { PassBuckets.bucket(for: $0) == .anytime }
        let later = active.filter { PassBuckets.bucket(for: $0) == .later }
        return List {
            if let next = nextUpcoming {
                Section {
                    NextEventBanner(pass: next) {
                        detailItem = PassDetailItem(id: next.id)
                    }
                }
            }
            bucketSection("今天", today)
            bucketSection("随时", anytime)
            bucketSection("以后", later)
            bucketSection("已完成", completed)
        }
        .listStyle(.insetGrouped)
    }

    /// 浮屏's list buckets by when the event happens (今天/随时/以后) with a
    /// count on the header, instead of a plain active/completed split.
    @ViewBuilder
    private func bucketSection(_ name: String, _ passes: [Pass]) -> some View {
        if !passes.isEmpty {
            Section {
                ForEach(passes) { pass in
                    row(pass)
                }
            } header: {
                HStack {
                    Text(name)
                    Spacer()
                    Text("\(passes.count)")
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                }
            }
        }
    }

    private func row(_ pass: Pass) -> some View {
        PassRowView(pass: pass) {
            detailItem = PassDetailItem(id: pass.id)
        }
    }

    /// 浮屏 shows the imminent event above the tab bar; 喵卡 has no tab bar, so
    /// the next event within 24 h gets a countdown strip on top of the list.
    private var nextUpcoming: Pass? {
        let now = Date()
        let horizon = now.addingTimeInterval(24 * 3600)
        return store.activePasses
            .filter { pass in
                guard let event = pass.presentation.countdownEnd else { return false }
                return event > now && event <= horizon
            }
            .min {
                ($0.presentation.countdownEnd ?? .distantFuture)
                    < ($1.presentation.countdownEnd ?? .distantFuture)
            }
    }

    private func importFromSystem() async {
        var events: [ImportedEvent] = []
        var errors: [String] = []
        do {
            events += try await PassEventKit.fetchUpcomingEvents()
        } catch {
            errors.append(error.localizedDescription)
        }
        do {
            events += try await PassEventKit.fetchUpcomingReminders()
        } catch {
            errors.append(error.localizedDescription)
        }
        let added = store.importSchedule(events)
        if added > 0 {
            store.lastResultNote = "导入了 \(added) 条日程（未来 14 天），已有的自动跳过。"
        } else if errors.isEmpty {
            store.lastResultNote = "未来 14 天没有新日程。"
        } else {
            store.lastError = errors.joined(separator: "\n")
        }
    }

    /// Lock Screen buttons run their intents with openAppWhenRun (no App Group
    /// on free signing), so the store mutations land here when the app comes up.
    private func consumeActivityFlags() {
        if let id = PassLiveActivityFlags.consumeComplete(),
           let pass = store.pass(id: id), !pass.isCompleted {
            store.markCompleted(pass)
            store.lastResultNote = "已在锁屏上标记「\(pass.presentation.title)」为\(pass.type.completionVerb)。"
        }
    }

    /// One plus button is the whole primary surface; everything else lives in
    /// the overflow menu.
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                showAddOptions = true
            } label: {
                Label("添加凭证", systemImage: "plus")
            }
            .disabled(store.isRecognizing)
        }
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                Button {
                    showSettings = true
                } label: {
                    Label("设置", systemImage: "gearshape")
                }
                Button {
                    showHistory = true
                } label: {
                    Label("回顾日历", systemImage: "calendar")
                }
                Button {
                    Task { await importFromSystem() }
                } label: {
                    Label("从日历/提醒事项导入", systemImage: "square.and.arrow.down")
                }
                .disabled(store.isRecognizing)
                // Automations live in the system Shortcuts app, not in 喵卡;
                // this deep link drops the user straight into the automation
                // editor where 喵卡's intents (添加凭证) are selectable.
                Button {
                    openURL(URL(string: "shortcuts://create-automation")!)
                } label: {
                    Label("自动化（打开快捷指令）", systemImage: "wand.and.stars")
                }
                if LiveActivityController.runningCount > 0 {
                    Button(role: .destructive) {
                        LiveActivityController.endAll()
                        for pass in store.activePasses {
                            store.setPinned(false, for: pass)
                        }
                    } label: {
                        Label("取消全部锁屏卡片", systemImage: "lock.open")
                    }
                }
                if !store.completedPasses.isEmpty {
                    Button(role: .destructive) {
                        store.deleteAllCompleted()
                    } label: {
                        Label("清空已完成", systemImage: "trash")
                    }
                }
            } label: {
                Label("更多", systemImage: "ellipsis.circle")
            }
        }
    }

    private func load(_ item: PhotosPickerItem) async {
        do {
            guard let data = try await item.loadTransferable(type: Data.self), !data.isEmpty else {
                store.lastError = "读不出这张图片的内容，换一张试试。"
                return
            }
            await store.recognize(imageData: data)
        } catch {
            store.lastError = "读取照片失败：\(error.localizedDescription)"
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { store.lastError != nil },
                set: { if !$0 { store.lastError = nil } })
    }

    private var noteBinding: Binding<Bool> {
        Binding(get: { store.lastResultNote != nil },
                set: { if !$0 { store.lastResultNote = nil } })
    }
}

/// Identifiable wrapper so `sheet(item:)` keeps the id through dismissal.
struct PassDetailItem: Identifiable {
    let id: UUID
}

struct EmptyPassesView: View {
    var body: some View {
        ContentUnavailableView {
            Label("还没有凭证", systemImage: "ticket")
        } description: {
            Text("点右上角的加号，选一张取餐码、车票、机票或电影票的截图。")
                .multilineTextAlignment(.center)
        }
        .padding()
    }
}

/// 列表顶部的临近事件横幅：24 小时内要发生的事，带活的倒计时。
struct NextEventBanner: View {
    let pass: Pass
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                Image(systemName: pass.type.symbolName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(pass.type.tint)
                    .frame(width: 30, height: 30)
                    .background(pass.type.tint.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(pass.presentation.title)
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                        .foregroundStyle(.primary)
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Text(countdown(now: context.date))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(pass.type.tint)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
    }

    private func countdown(now: Date) -> String {
        guard let event = pass.presentation.countdownEnd else { return pass.presentation.secondary }
        let verb = pass.presentation.countdownLabel ?? "开始"
        let interval = event.timeIntervalSince(now)
        if interval <= 0 { return "正在进行" }
        let minutes = Int(interval / 60)
        if minutes < 1 { return "马上开始" }
        if minutes < 60 { return "\(verb)还有 \(minutes) 分钟" }
        let hours = minutes / 60
        if hours < 24 { return "\(verb)还有 \(hours) 小时 \(minutes % 60) 分" }
        return "\(verb)：\(PassFormatter.dateTime(event))"
    }
}

/// Recognition costs 10-20 s of paid model time. An elapsed counter is the only
/// honest progress signal available for a single opaque HTTP call.
struct RecognizingOverlay: View {
    let message: String
    let startedAt: Date

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 14) {
                ProgressView()
                    .controlSize(.large)
                Text(message)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                TimelineView(.periodic(from: startedAt, by: 1)) { context in
                    let seconds = Int(context.date.timeIntervalSince(startedAt))
                    Text("已等待 \(seconds) 秒")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(24)
            .frame(maxWidth: 280)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        }
    }
}
