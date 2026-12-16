import PhotosUI
import SwiftUI

@MainActor
struct PassListView: View {
    @EnvironmentObject private var store: PassStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var pickerItem: PhotosPickerItem?
    @State private var showSettings = false
    @State private var showArchive = false
    @State private var showAddOptions = false
    @State private var showCamera = false
    @State private var showPhotoPicker = false
    @State private var searchText = ""
    @State private var detailItem: PassDetailItem?
    @State private var pendingClipboard: Data?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !store.passes.isEmpty { searchField }
                Group {
                    if store.passes.isEmpty {
                        EmptyPassesView {
                            addMenu {
                                Label("新增凭证", systemImage: "plus")
                                    .font(.headline)
                            }
                        }
                    } else if filteredPasses.isEmpty {
                        ContentUnavailableView("没有符合条件的凭证",
                                               systemImage: "magnifyingglass",
                                               description: Text("换个词试试，或清空搜索。"))
                    } else {
                        passList
                    }
                }
            }
            .navigationTitle("凭证")
            // 空状态也用默认标题栏：上一版透明标题栏 + 墙顶到标题下，会让「凭证」跟着墙一起被滚走。
            // 现在墙从标题下方开始，标题钉在导航区不再被带走。
            .overlay(alignment: .bottomTrailing) {
                // 浮屏的形态：有凭证之后右下角出现蓝色圆形加号。
                if !store.passes.isEmpty && !store.isRecognizing {
                    addMenu {
                        Image(systemName: "plus")
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 64, height: 64)
                            .background(Color.accentColor, in: Circle())
                            .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                    }
                    .padding(.trailing, 20)
                    // 抬高到胶囊栏上方一段距离，避免和胶囊挤在同一行。再往下挪 50（130→80）。
                    .padding(.bottom, 80)
                }
            }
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
            .onAppear { consumePendingWork() }
            .onChange(of: scenePhase) { _, phase in
                // The Shortcuts intent may fire while the app is already open.
                if phase == .active {
                    consumePendingWork()
                    Task { await store.foregroundSync() }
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
        .sheet(isPresented: $showArchive) {
            ArchiveView()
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
                    Task { await recognize(data) }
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
        .confirmationDialog("检测到复制的图片",
                            isPresented: Binding(get: { pendingClipboard != nil },
                                                 set: { if !$0 { pendingClipboard = nil } }),
                            titleVisibility: .visible) {
            Button("识别这张") {
                guard let data = pendingClipboard else { return }
                pendingClipboard = nil
                Task { await recognize(data) }
            }
            Button("忽略", role: .cancel) { pendingClipboard = nil }
        } message: {
            Text("剪贴板里有一张新图片，要当成凭证识别吗？")
        }
    }

    private var filteredPasses: [Pass] {
        PassSearch.filter(store.activePasses, query: searchText)
    }

    private var passList: some View {
        let active = filteredPasses
        let today = active.filter { PassBuckets.bucket(for: $0) == .today }
        let anytime = active.filter { PassBuckets.bucket(for: $0) == .anytime }
        let later = active.filter { PassBuckets.bucket(for: $0) == .later }
        let expired = active.filter { PassBuckets.bucket(for: $0) == .expired }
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
            bucketSection("已过期", expired, dimmed: true,
                          footer: "时间已过的凭证会归到这里，左滑即可核销。")
        }
        .listStyle(.insetGrouped)
    }

    /// 搜索框放在页面顶部：SwiftUI 的 .searchable 会把搜索条渲染到底部，
    /// 正好压在浮动胶囊 tab 栏上，所以这里是手写的字段。
    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            TextField("搜索品牌、车次、地点、编号", text: $searchText)
                .font(.subheadline)
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    /// 加号做成 Menu 而不是 confirmationDialog：菜单会贴着按钮弹出，
    /// 不会出现选项飘在屏幕另一头、离按钮很远的问题。
    private func addMenu<L: View>(@ViewBuilder label: () -> L) -> some View {
        Menu {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button {
                    showCamera = true
                } label: {
                    Label("拍照识别", systemImage: "camera")
                }
            }
            Button {
                showPhotoPicker = true
            } label: {
                Label("从相册选择", systemImage: "photo")
            }
        } label: {
            label()
        }
    }

    /// 浮屏's list buckets by when the event happens (今天/随时/以后) with a
    /// count on the header, instead of a plain active/completed split.
    @ViewBuilder
    private func bucketSection(_ name: String, _ passes: [Pass],
                               dimmed: Bool = false, footer: String? = nil) -> some View {
        if !passes.isEmpty {
            Section {
                ForEach(passes) { pass in
                    row(pass, dimmed: dimmed)
                }
            } header: {
                HStack {
                    Text(name)
                    Spacer()
                    Text("\(passes.count)")
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                }
            } footer: {
                if let footer {
                    Text(footer)
                }
            }
        }
    }

    private func row(_ pass: Pass, dimmed: Bool = false) -> some View {
        PassRowView(pass: pass, dimmed: dimmed) {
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

    /// Everything queued by Shortcuts intents and Lock Screen buttons lands
    /// here when the app is (or comes) active.
    private func consumePendingWork() {
        if PendingAppAction.consumeAdd() {
            // 方案A：双击背面进来，先自动取「最近一张截图」直接识别(沿用识别后自动钉锁屏)；
            // 取不到(没授权/没截图)才回退到手动选图。
            Task { @MainActor in
                if let data = await ScreenshotFetcher.latestScreenshotData() {
                    await recognize(data)
                } else {
                    showAddOptions = true
                }
            }
        }
        consumeActivityFlags()
        // SMS automation: the intent already carries the message text; the
        // whole point is a hands-free pin, so it always goes to the lock screen.
        if let text = PendingAppAction.consumeText() {
            Task {
                if let pass = await store.recognizeText(text) {
                    store.pinToLockScreen(pass)
                }
            }
        }
        if pendingClipboard == nil, let data = AutoCollect.freshClipboardImage() {
            pendingClipboard = data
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
        if let destination = PassLiveActivityFlags.consumeNavigation() {
            let app = AppSettings.shared.navigationApp
            Task { await NavigationLauncher.open(destination: destination, app: app) }
        }
    }

    /// Shared by camera and photo picker; honors the Back-Tap intent's
    /// "识别后固定到锁屏" parameter.
    private func recognize(_ data: Data) async {
        let wantPin = PendingAppAction.consumeAutoPin()
        guard let pass = await store.recognize(imageData: data) else { return }
        if wantPin { store.pinToLockScreen(pass) }
    }

    /// 浮屏的排布：左上角归档，右上角人头像进设置；添加走右下角加号。
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                showArchive = true
            } label: {
                Label("归档", systemImage: "archivebox")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                showSettings = true
            } label: {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func load(_ item: PhotosPickerItem) async {
        do {
            guard let data = try await item.loadTransferable(type: Data.self), !data.isEmpty else {
                store.lastError = "读不出这张图片的内容，换一张试试。"
                return
            }
            await recognize(data)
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

/// 归档：已完成的凭证收在这里，不再混在主列表的「已完成」分组里。
struct ArchiveView: View {
    @EnvironmentObject private var store: PassStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if store.completedPasses.isEmpty {
                    ContentUnavailableView("归档是空的",
                                           systemImage: "archivebox",
                                           description: Text("完成的凭证会收进这里。"))
                } else {
                    List {
                        if LiveActivityController.runningCount > 0 {
                            Section {
                                Button(role: .destructive) {
                                    LiveActivityController.endAll()
                                    for pass in store.activePasses {
                                        store.setPinned(false, for: pass)
                                    }
                                } label: {
                                    Label("取消全部锁屏卡片", systemImage: "lock.open")
                                }
                            }
                        }
                        Section {
                            ForEach(store.completedPasses) { pass in
                                row(pass)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("归档")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if !store.completedPasses.isEmpty {
                        Button(role: .destructive) {
                            store.deleteAllCompleted()
                        } label: {
                            Text("清空")
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(28)
        .presentationDragIndicator(.visible)
    }

    private func row(_ pass: Pass) -> some View {
        HStack(spacing: 10) {
            PassBrandIcon(pass: pass, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(pass.presentation.title)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                Text(pass.completedAt.map(PassFormatter.dateTime) ?? "")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button("恢复") {
                let store = self.store
                let title = pass.presentation.title
                store.reopen(pass)
                // 恢复的凭证挪到主列表最前，关掉归档页让用户直接看到它。
                dismiss()
                // 「提示」alert 挂在列表上，和这个 sheet 同层。同一帧里 dismiss + 呈现
                // alert 会被 SwiftUI 撕掉（"闪一下就没了"），所以等退场动画结束再弹。
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                    store.lastResultNote = "已恢复「\(title)」，回到凭证列表了。"
                }
            }
            .font(.caption)
            Button(role: .destructive) {
                store.delete(ids: [pass.id])
            } label: {
                Image(systemName: "trash")
            }
        }
    }
}

struct EmptyPassesView<AddButton: View>: View {
    @ViewBuilder var addButton: () -> AddButton

    var body: some View {
        ZStack(alignment: .bottom) {
            Color(uiColor: .systemGroupedBackground)
            // B：没凭证时满屏铺一面浅色品牌墙做引导，一行两个圆角彩色卡，能手动拖动、
            // 松手后自动漂移从当前位置无缝续滚；只留一个「新增凭证」按钮，不加标题说明。
            // 不再 ignoresSafeArea(top)：让墙从「凭证」标题下方开始，标题不再被墙带走。
            CardWall(cards: WallCard.brandSamples(), columns: 2)
            // 按钮贴着悬浮胶囊 tab 栏上方：底部留 ~80pt（和非空状态右下角加号同一已验证高度），
            // 正好在胶囊栏上面，既不重合也不离太远。
            addButton()
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .tint(.blue)
                .padding(.bottom, 80)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 列表顶部的临近事件横幅：24 小时内要发生的事，带活的倒计时。
struct NextEventBanner: View {
    let pass: Pass
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                PassBrandIcon(pass: pass, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(pass.presentation.title)
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                        .foregroundStyle(.primary)
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Text(countdown(now: context.date))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(pass.accentTint)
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
