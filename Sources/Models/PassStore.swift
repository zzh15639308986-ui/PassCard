import Foundation

/// Single JSON file in Application Support. No App Group, no Core Data: the
/// widget extension gets everything it needs from the activity payload.
@MainActor
final class PassStore: ObservableObject {
    @Published private(set) var passes: [Pass] = []
    @Published private(set) var isRecognizing = false
    @Published private(set) var recognitionStartedAt: Date?
    /// Shown verbatim under the spinner. Recognition takes 10-20 s, and a
    /// silent spinner reads as a hung app.
    @Published var progressMessage = ""
    @Published var lastError: String?
    /// Set after a recognition whose result failed backend validation, so the
    /// UI can say what is missing instead of failing silently.
    @Published var lastResultNote: String?

    private let fileURL: URL

    init() {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let storeURL = directory.appendingPathComponent("PassCards", isDirectory: true)
        try? FileManager.default.createDirectory(at: storeURL, withIntermediateDirectories: true)
        self.fileURL = storeURL.appendingPathComponent("passes.json")
        load()
    }

    var activePasses: [Pass] { passes.filter { !$0.isCompleted } }
    var completedPasses: [Pass] { passes.filter(\.isCompleted) }

    // MARK: - Recognition

    func recognize(imageData: Data) async -> Pass? {
        guard !isRecognizing else { return nil }

        let client: RecognitionClient
        do {
            client = try RecognitionClient.current()
        } catch {
            lastError = error.localizedDescription
            return nil
        }

        isRecognizing = true
        recognitionStartedAt = Date()
        lastError = nil
        lastResultNote = nil
        progressMessage = "正在压缩图片…"

        let prepared = await Task.detached(priority: .userInitiated) {
            ImagePreparer.prepare(imageData)
        }.value

        progressMessage = "正在识别，通常需要 10 到 20 秒…"
        defer {
            isRecognizing = false
            recognitionStartedAt = nil
            progressMessage = ""
        }

        do {
            let result = try await client.recognize(prepared)
            let pass = Pass(type: result.type,
                            fields: result.fields,
                            imageSHA256: result.imageSha256)
            insert(pass)

            if result.ok {
                lastResultNote = nil
            } else if result.type == .unknown {
                lastResultNote = "这张截图里没有认出可用的凭证。已按「未识别」保存，你可以手动删掉。"
            } else {
                lastResultNote = "识别不完整：\(result.errors.joined(separator: "；"))"
            }
            return pass
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    /// SMS bodies arrive from a Shortcuts automation as text; rendering them
    /// into an image reuses the whole screenshot pipeline unchanged.
    func recognizeText(_ text: String) async -> Pass? {
        let data = TextSnapshot.imageData(for: text)
        guard !data.isEmpty else {
            lastError = "短信内容生成图片失败，重试一次。"
            return nil
        }
        return await recognize(imageData: data)
    }

    /// 浮屏's 「提醒事项和日历自动导进来」: next-14-days events and due
    /// reminders become local-only passes, duplicates skipped.
    func importFromSystem() async {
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
        let added = importSchedule(events)
        if added > 0 {
            lastResultNote = "导入了 \(added) 条日程（未来 14 天），已有的自动跳过。"
        } else if errors.isEmpty {
            lastResultNote = "未来 14 天没有新日程。"
        } else {
            lastError = errors.joined(separator: "\n")
        }
    }

    // MARK: - Mutations

    func pass(id: UUID) -> Pass? {
        passes.first { $0.id == id }
    }

    func insert(_ pass: Pass) {
        passes.insert(pass, at: 0)
        save()
    }

    func markCompleted(_ pass: Pass) {
        guard let index = passes.firstIndex(where: { $0.id == pass.id }) else { return }
        passes[index].markCompleted()
        PassReminders.cancel(id: pass.id)
        // A completed pass has nothing left to show on the Lock Screen.
        LiveActivityController.end(for: pass.id)
        save()
    }

    func reopen(_ pass: Pass) {
        guard let index = passes.firstIndex(where: { $0.id == pass.id }) else { return }
        passes[index].reopen()
        LiveActivityController.refresh(for: passes[index])
        save()
    }

    func setPinned(_ pinned: Bool, for pass: Pass) {
        guard let index = passes.firstIndex(where: { $0.id == pass.id }) else { return }
        passes[index].isPinned = pinned
        save()
    }

    func setReminder(_ enabled: Bool, for pass: Pass) {
        guard let index = passes.firstIndex(where: { $0.id == pass.id }) else { return }
        passes[index].reminderEnabled = enabled
        save()
    }

    /// Manual field correction — 浮屏 lets a missing seat be filled in by hand.
    /// Values are stored as strings; a date-shaped string is picked up by the
    /// existing parser, so editing depart_at also moves the countdown.
    func setField(_ key: String, value: String, for pass: Pass) {
        guard let index = passes.firstIndex(where: { $0.id == pass.id }) else { return }
        passes[index].fields[key] = .string(value)
        // Without this the pinned card keeps showing the pre-edit values
        // until it is manually removed and re-added.
        LiveActivityController.refresh(for: passes[index])
        save()
    }

    func delete(ids: [UUID]) {
        let removing = Set(ids)
        PassReminders.cancel(ids: ids)
        for id in ids {
            removeCover(id: id)
            LiveActivityController.end(for: id)
        }
        passes.removeAll { removing.contains($0.id) }
        save()
    }

    // MARK: - Custom covers

    /// User-picked artwork (a movie poster screenshot, a brand logo) lives as
    /// a file beside passes.json; the file's existence is the truth, so the
    /// Pass schema stays untouched and old stores keep decoding.
    private var coversDirectory: URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("covers", isDirectory: true)
    }

    private func coverFile(id: UUID) -> URL {
        coversDirectory.appendingPathComponent(id.uuidString + ".jpg")
    }

    func coverURL(for pass: Pass) -> URL? {
        let url = coverFile(id: pass.id)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func setCover(_ imageData: Data, for pass: Pass) {
        do {
            try FileManager.default.createDirectory(at: coversDirectory,
                                                    withIntermediateDirectories: true)
            try ImagePreparer.prepare(imageData).data.write(to: coverFile(id: pass.id),
                                                            options: .atomic)
        } catch {
            lastError = "封面保存失败：\(error.localizedDescription)"
        }
    }

    func removeCover(id: UUID) {
        try? FileManager.default.removeItem(at: coverFile(id: id))
    }

    func deleteAllCompleted() {
        passes.removeAll(where: \.isCompleted)
        save()
    }

    /// Returns how many events were actually added; duplicates of passes
    /// already imported are skipped.
    @discardableResult
    func importSchedule(_ events: [ImportedEvent]) -> Int {
        let fresh = PassImport.dedupe(events, against: passes)
        for event in fresh {
            passes.insert(PassImport.pass(from: event), at: 0)
        }
        if !fresh.isEmpty { save() }
        return fresh.count
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        do {
            passes = try Pass.storeDecoder().decode([Pass].self, from: data)
        } catch {
            // A corrupt store must not brick the app; keep the file for autopsy
            // and start empty.
            try? FileManager.default.moveItem(
                at: fileURL,
                to: fileURL.deletingLastPathComponent().appendingPathComponent("passes.corrupt.json"))
            passes = []
        }
    }

    private func save() {
        do {
            let data = try Pass.storeEncoder().encode(passes)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            lastError = "保存失败：\(error.localizedDescription)"
        }
    }
}
