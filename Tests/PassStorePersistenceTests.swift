import XCTest
@testable import PassCard

/// Persistence and import-rejection plumbing: the store's own file, the
/// 「删一次就永远不再自动收进来」 dedupe keys, and the batched write that
/// replaced the per-pass read-modify-write.
final class PassStorePersistenceTests: XCTestCase {

    private func makeStoreDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PassStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func eventPass(title: String, start: Date) -> (ImportedEvent, Pass) {
        let event = ImportedEvent(title: title, start: start, end: nil, location: nil, source: "工作")
        return (event, PassImport.pass(from: event))
    }

    private func restoreRejections(_ saved: [String]?) {
        let defaults = UserDefaults.standard
        if let saved { defaults.set(saved, forKey: "rejectedImports") }
        else { defaults.removeObject(forKey: "rejectedImports") }
    }

    // MARK: - Store file

    @MainActor
    func testStoreFileRoundTripsInsertsEditsAndDeletions() throws {
        let directory = try makeStoreDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = PassStore(directory: directory)
        XCTAssertTrue(store.passes.isEmpty)

        let pass = Pass(type: .movie, fields: ["title": .string("夜行列车"),
                                               "seat": .string("3车厢 12A")])
        store.insert(pass)
        store.setField("seat", value: "3车厢 12B", for: pass)

        // A second instance reads what the first wrote: the file, not memory,
        // is the truth the next launch depends on.
        let reloaded = PassStore(directory: directory)
        XCTAssertEqual(reloaded.passes.count, 1)
        XCTAssertEqual(reloaded.pass(id: pass.id)?.fields.text("seat"), "3车厢 12B")

        reloaded.delete(ids: [pass.id])
        XCTAssertTrue(PassStore(directory: directory).passes.isEmpty)
    }

    @MainActor
    func testCorruptStoreFileIsQuarantinedInsteadOfBricking() throws {
        let directory = try makeStoreDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data("{ 这不是 JSON".utf8)
            .write(to: directory.appendingPathComponent("passes.json"))

        let store = PassStore(directory: directory)
        XCTAssertTrue(store.passes.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: directory.appendingPathComponent("passes.corrupt.json").path))
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: directory.appendingPathComponent("passes.json").path))
    }

    // MARK: - Import rejection

    @MainActor
    func testBatchRejectKeepsExistingKeysAndIgnoresRepeats() {
        let defaults = UserDefaults.standard
        let saved = defaults.stringArray(forKey: "rejectedImports")
        defer { restoreRejections(saved) }

        defaults.set(["seed"], forKey: "rejectedImports")
        AutoCollect.rejectImportKeys(["a", "b", "a"])
        XCTAssertEqual(AutoCollect.rejectedImportKeys, Set(["seed", "a", "b"]))
        XCTAssertTrue(AutoCollect.isImportRejected("a"))

        // Nothing new means nothing is written, so a repeated delete of the
        // same pass cannot churn the stored array.
        AutoCollect.rejectImportKeys(["a"])
        AutoCollect.rejectImportKeys([])
        XCTAssertEqual(AutoCollect.rejectedImportKeys, Set(["seed", "a", "b"]))
    }

    @MainActor
    func testDeleteRejectsOnlyTheEventPassesItRemoved() throws {
        let defaults = UserDefaults.standard
        let saved = defaults.stringArray(forKey: "rejectedImports")
        defer { restoreRejections(saved) }
        defaults.removeObject(forKey: "rejectedImports")

        let directory = try makeStoreDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = PassStore(directory: directory)

        let start = Date(timeIntervalSince1970: 2_000_000_000)
        let (deletedEvent, deletedPass) = eventPass(title: "洗牙复诊", start: start)
        let (keptEvent, keptPass) = eventPass(title: "例会", start: start.addingTimeInterval(86_400))
        let poster = Pass(type: .movie, fields: ["title": .string("夜行列车")])
        for pass in [deletedPass, keptPass, poster] { store.insert(pass) }

        store.delete(ids: [deletedPass.id, poster.id])

        XCTAssertTrue(AutoCollect.isImportRejected(PassImport.dedupeKey(deletedEvent)),
                      "删掉的日程必须记进拒绝键，否则下次静默导入会原样收回来")
        XCTAssertFalse(AutoCollect.isImportRejected(PassImport.dedupeKey(keptEvent)))
        XCTAssertEqual(AutoCollect.rejectedImportKeys.count, 1,
                       "非日程卡没有导入来源，不该留下拒绝键")
        XCTAssertEqual(store.passes.map(\.id), [keptPass.id])
    }

    @MainActor
    func testDeleteAllCompletedRejectsOnlyCompletedPasses() throws {
        let defaults = UserDefaults.standard
        let saved = defaults.stringArray(forKey: "rejectedImports")
        defer { restoreRejections(saved) }
        defaults.removeObject(forKey: "rejectedImports")

        let directory = try makeStoreDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = PassStore(directory: directory)

        let start = Date(timeIntervalSince1970: 2_000_000_000)
        let (doneEvent, donePass) = eventPass(title: "已完成的车票", start: start)
        let (openEvent, openPass) = eventPass(title: "还没走的车票", start: start.addingTimeInterval(86_400))
        store.insert(donePass)
        store.insert(openPass)
        store.markCompleted(donePass)

        store.deleteAllCompleted()

        XCTAssertTrue(AutoCollect.isImportRejected(PassImport.dedupeKey(doneEvent)))
        XCTAssertFalse(AutoCollect.isImportRejected(PassImport.dedupeKey(openEvent)))
        XCTAssertEqual(store.passes.map(\.id), [openPass.id])
    }

    @MainActor
    func testImportFilterHonoursRejectKeys() throws {
        let defaults = UserDefaults.standard
        let saved = defaults.stringArray(forKey: "rejectedImports")
        defer { restoreRejections(saved) }

        let start = Date(timeIntervalSince1970: 2_000_000_000)
        let (rejectedEvent, _) = eventPass(title: "洗牙复诊", start: start)
        let (freshEvent, _) = eventPass(title: "例会", start: start.addingTimeInterval(86_400))
        defaults.set([PassImport.dedupeKey(rejectedEvent)], forKey: "rejectedImports")

        // The predicate importFromSystem/autoImportFromSystem apply, with the
        // rejection set read once instead of once per event.
        let rejected = AutoCollect.rejectedImportKeys
        var events = [rejectedEvent, freshEvent]
        events.removeAll { rejected.contains(PassImport.dedupeKey($0)) }
        XCTAssertEqual(events, [freshEvent])
    }

    @MainActor
    func testRejectKeysAreBoundedAndEvictOldest() {
        let defaults = UserDefaults.standard
        let saved = defaults.stringArray(forKey: "rejectedImports")
        defer { restoreRejections(saved) }
        defaults.removeObject(forKey: "rejectedImports")

        let cap = AutoCollect.maxRejectedKeys
        let overflow = cap + 10
        AutoCollect.rejectImportKeys((0..<overflow).map { "k\($0)" })

        XCTAssertEqual(AutoCollect.rejectedImportKeys.count, cap,
                       "拒绝键必须有上限，否则只增不减迟早撑爆 UserDefaults")
        // Oldest 10 evicted; everything from k10 up retained.
        XCTAssertFalse(AutoCollect.isImportRejected("k0"))
        XCTAssertFalse(AutoCollect.isImportRejected("k9"))
        XCTAssertTrue(AutoCollect.isImportRejected("k10"),
                      "淘汰只丢最旧的，较新的键必须仍在")
        XCTAssertTrue(AutoCollect.isImportRejected("k\(overflow - 1)"))
    }
}
