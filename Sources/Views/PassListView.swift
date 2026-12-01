import PhotosUI
import SwiftUI

@MainActor
struct PassListView: View {
    @EnvironmentObject private var store: PassStore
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
        .alert("识别结果", isPresented: noteBinding) {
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
        return List {
            if !active.isEmpty {
                Section("进行中") {
                    ForEach(active) { pass in
                        row(pass)
                    }
                }
            }
            if !completed.isEmpty {
                Section("已完成") {
                    ForEach(completed) { pass in
                        row(pass)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func row(_ pass: Pass) -> some View {
        PassRowView(pass: pass) {
            detailItem = PassDetailItem(id: pass.id)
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
