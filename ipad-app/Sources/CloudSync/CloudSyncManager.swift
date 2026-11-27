import CloudKit
import CryptoKit
import Foundation
import Observation

// MARK: - 同步操作

enum SyncOp: Equatable, Codable {
    case saveDoc(String)
    case deleteDoc(String)
    case saveReflow(String)
    case deleteReflow(String)
    case saveView(String)
    case deleteView(String)
    case saveOrder

    var isDelete: Bool {
        switch self {
        case .deleteDoc, .deleteReflow, .deleteView: return true
        default: return false
        }
    }

    func recordID(zone: CKRecordZone.ID) -> CKRecord.ID {
        switch self {
        case .saveDoc(let id), .deleteDoc(let id):
            return CKRecord.ID(recordName: Self.recordName(prefix: "doc", key: id), zoneID: zone)
        case .saveReflow(let id), .deleteReflow(let id):
            return CKRecord.ID(recordName: Self.recordName(prefix: "reflow", key: id), zoneID: zone)
        case .saveView(let id), .deleteView(let id):
            return CKRecord.ID(recordName: Self.recordName(prefix: "view", key: id), zoneID: zone)
        case .saveOrder:
            return CKRecord.ID(recordName: Self.metaRecordName, zoneID: zone)
        }
    }

    static func recordName(prefix: String, key: String) -> String {
        let enc = key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? key
        if enc.count <= 200 { return prefix + "." + enc }
        let digest = SHA256.hash(data: Data(key.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return prefix + ".h" + digest
    }

    /// recordName → key（"meta." 前缀返回 nil）
    static func key(fromRecordName name: String) -> String? {
        guard let dot = name.firstIndex(of: "."), name[..<dot] != "meta" else { return nil }
        let rest = String(name[name.index(after: dot)...])
        return rest.removingPercentEncoding ?? rest
    }

    static func prefix(fromRecordName name: String) -> String {
        name.split(separator: ".", maxSplits: 1).first.map(String.init) ?? ""
    }

    static let metaRecordName = "meta.library"
}

// MARK: - 待推送日志（掉电安全，本地文件持久化）

struct SyncPending: Codable {
    var ops: [SyncOp] = []
    var didInitialPush: Bool = false
    var didEnsureZone: Bool = false
    var orderModifiedAt: Double = 0

    mutating func enqueue(_ op: SyncOp) {
        ops.removeAll { $0 == op }
        ops.append(op)
    }

    mutating func removeOps(matching rid: CKRecord.ID, zone: CKRecordZone.ID) {
        ops.removeAll { $0.recordID(zone: zone) == rid }
    }
}

// MARK: - 阶段

enum SyncPhase: String {
    case off = "未启用"
    case noAccount = "未登录 iCloud"
    case working = "同步中…"
    case idle = "已同步"
    case error = "同步出错"
}

// MARK: - 管理器

@MainActor
@Observable
final class CloudSyncManager: CKSyncEngineDelegate {
    static let shared = CloudSyncManager()

    static let containerID = "iCloud.com.liaosong.fintechlibrary"
    static let zoneName = "LibraryZone"

    private(set) var phase: SyncPhase = .off
    private(set) var lastSync: Date?
    private(set) var lastError: String?
    /// 最近同步事件（新在前，最多 30 条），设置页可见，便于远端排障
    private(set) var syncLog: [String] = []

    private weak var store: LibraryStore?
    private var engine: CKSyncEngine?
    private var zoneID = CKRecordZone.ID(zoneName: CloudSyncManager.zoneName)
    private var pending = SyncPending()
    private var started = false
    /// 无 entitlement 的构建（UI 测试）置 false，彻底禁止触碰 CloudKit
    private var usable = true
    private var inFlight: [CKRecord.ID: SyncOp] = [:]

    private let fm = FileManager.default
    private var storeDir: URL {
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("Library", isDirectory: true)
    }
    private var pendingURL: URL { storeDir.appendingPathComponent("sync-pending.json") }
    private var stateURL: URL { storeDir.appendingPathComponent("sync-state.bin") }

    private init() {
        if let raw = try? Data(contentsOf: pendingURL),
           let decoded = try? JSONDecoder().decode(SyncPending.self, from: raw) {
            pending = decoded
        }
    }

    private func log(_ msg: String) {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss"
        syncLog.insert("[\(fmt.string(from: Date()))] \(msg)", at: 0)
        if syncLog.count > 30 { syncLog.removeLast(syncLog.count - 30) }
    }

    // MARK: 启动

    func attach(store: LibraryStore) {
        guard !started else { return }
        started = true
        self.store = store
        // UI 测试构建无签名（无 CloudKit entitlement），CKContainer 初始化会直接 trap；
        // 测试通过 -uiTestMode 显式禁用同步
        let pi = ProcessInfo.processInfo
        if pi.arguments.contains("-uiTestMode") || pi.environment["XCTestConfigurationFilePath"] != nil {
            usable = false
            phase = .off
            return
        }
        Task { await evaluateAccount() }
    }

    func applicationBecameActive() {
        guard started, usable, engine == nil, phase != .working else { return }
        Task { await evaluateAccount() }
    }

    private func evaluateAccount() async {
        guard usable else { phase = .off; return }
        let container = CKContainer(identifier: Self.containerID)
        let status = (try? await container.accountStatus()) ?? .couldNotDetermine
        guard status == .available else {
            phase = .noAccount
            engine = nil
            return
        }
        setupEngine(container: container)
    }

    private func setupEngine(container: CKContainer) {
        guard engine == nil, let store else { return }
        phase = .working
        let state = (try? Data(contentsOf: stateURL))
            .flatMap { try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0) }
        engine = CKSyncEngine(CKSyncEngine.Configuration(
            database: container.privateCloudDatabase,
            stateSerialization: state,
            delegate: self
        ))
        guard engine != nil else {
            phase = .error
            lastError = "初始化同步引擎失败"
            return
        }
        // zone 创建走 pendingDatabaseChanges（幂等；重复 save 服务端无副作用）
        if !pending.didEnsureZone {
            engine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
            pending.didEnsureZone = true
            savePendingToDisk()
        }
        scheduleAll()
        Task { [weak self] in
            do {
                try await self?.engine?.fetchChanges()
                try await self?.engine?.sendChanges()
                // 首次全量上传：不能依赖 fetchedDatabaseChanges 事件（远端为空时可能不触发）
                await MainActor.run { [weak self] in self?.initialPushIfNeeded() }
                try await self?.engine?.sendChanges()
                await MainActor.run { [weak self] in
                    if self?.phase == .working {
                        self?.phase = .idle
                        self?.lastSync = Date()
                    }
                }
            } catch {
                await MainActor.run { [weak self] in
                    self?.phase = .error
                    self?.lastError = error.localizedDescription
                    self?.log("同步失败：\(error.localizedDescription)")
                }
            }
        }
    }

    /// 首次启用：现有资料库全量上云（PDF、重排缓存、视图、顺序）
    private func initialPushIfNeeded() {
        guard !pending.didInitialPush, let store else { return }
        for id in store.data.order { pending.enqueue(.saveDoc(id)) }
        for id in store.aiMeta.keys { pending.enqueue(.saveReflow(id)) }
        for v in store.views { pending.enqueue(.saveView(v.id)) }
        pending.enqueue(.saveOrder)
        pending.didInitialPush = true
        savePendingToDisk()
        scheduleAll()
        log("首次全量上传已入队：\(store.data.order.count) 篇文献、\(store.aiMeta.count) 篇缓存")
    }

    private func scheduleAll() {
        guard let engine, !pending.ops.isEmpty else { return }
        let changes: [CKSyncEngine.PendingRecordZoneChange] = pending.ops.map { op in
            let rid = op.recordID(zone: zoneID)
            return op.isDelete ? .deleteRecord(rid) : .saveRecord(rid)
        }
        engine.state.add(pendingRecordZoneChanges: changes)
    }

    // MARK: 变更入口（LibraryStore 主线程调用）

    func noteDocsChanged(_ ids: [String]) {
        for id in ids { enqueue(.saveDoc(id)) }
    }

    func noteDocsDeleted(_ ids: [String]) {
        for id in ids { enqueue(.deleteDoc(id)) }
    }

    func noteReflowChanged(_ id: String) { enqueue(.saveReflow(id)) }
    func noteReflowDeleted(_ id: String) { enqueue(.deleteReflow(id)) }
    func noteViewChanged(_ id: String) { enqueue(.saveView(id)) }
    func noteViewDeleted(_ id: String) { enqueue(.deleteView(id)) }
    func noteOrderChanged() { enqueue(.saveOrder) }

    /// 恢复工具：忽略 didInitialPush，把整个资料库重新入队上传
    func reuploadEverything() {
        guard let store, engine != nil else { return }
        pending.didInitialPush = false
        initialPushIfNeeded()
        syncNow()
        log("手动触发全量重新上传")
    }

    func syncNow() {
        guard let engine else {
            Task { await evaluateAccount() }
            return
        }
        phase = .working
        scheduleAll()
        Task { [weak self] in
            do {
                try await engine.fetchChanges()
                try await engine.sendChanges()
                await MainActor.run { [weak self] in
                    if self?.phase == .working { self?.phase = .idle }
                    self?.lastSync = Date()
                }
            } catch {
                let ns = error as NSError
                let isBusy = (ns.domain == CKErrorDomain && ns.code == 15)
                await MainActor.run { [weak self] in
                    // zoneBusy(15) 为服务端暂时性忙碌：挂起项保留，引擎会自动重试
                    if isBusy {
                        self?.phase = .idle
                        self?.lastError = "iCloud 服务端暂时忙碌，已保留改动并自动重试"
                        self?.log("服务端忙（zoneBusy），待重试")
                    } else {
                        self?.phase = .error
                        self?.lastError = error.localizedDescription
                        self?.log("同步失败：\(error.localizedDescription)")
                    }
                }
            }
        }
    }

    private func enqueue(_ op: SyncOp) {
        pending.enqueue(op)
        savePendingToDisk()
        guard let engine else { return }
        let rid = op.recordID(zone: zoneID)
        engine.state.add(pendingRecordZoneChanges: [op.isDelete ? .deleteRecord(rid) : .saveRecord(rid)])
    }

    private func savePendingToDisk() {
        if let raw = try? JSONEncoder().encode(pending) {
            try? raw.write(to: pendingURL, options: .atomic)
        }
    }

    // MARK: CKSyncEngineDelegate

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case .stateUpdate(let e):
            if let raw = try? JSONEncoder().encode(e.stateSerialization) {
                try? raw.write(to: stateURL, options: .atomic)
            }
        case .fetchedRecordZoneChanges(let e):
            let saved = e.modifications.count, deleted = e.deletions.count
            if saved + deleted > 0 { log("从 iCloud 拉取：更新 \(saved) 条，删除 \(deleted) 条") }
            applyFetched(e)
        case .fetchedDatabaseChanges:
            initialPushIfNeeded()
            if phase == .working { phase = .idle; lastSync = Date() }
        case .sentRecordZoneChanges(let e):
            if !e.savedRecords.isEmpty || !e.deletedRecordIDs.isEmpty {
                log("已上传：\(e.savedRecords.count) 条记录（删除 \(e.deletedRecordIDs.count) 条）")
            }
            for failed in e.failedRecordSaves {
                log("上传失败：\(failed.record.recordType) —— \(failed.error.localizedDescription)")
                lastError = "部分记录上传失败：\(failed.error.localizedDescription)"
            }
            handleSent(e)
        case .accountChange(let e):
            switch e.changeType {
            case .signIn:
                engine = nil
                await evaluateAccount()
            case .signOut:
                engine = nil
                phase = .noAccount
            case .switchAccounts:
                engine = nil
                await evaluateAccount()
            }
        case .willSendChanges, .willFetchChanges, .willFetchRecordZoneChanges:
            if phase != .error { phase = .working }
        case .didSendChanges, .didFetchChanges, .didFetchRecordZoneChanges:
            if phase == .working { phase = .idle; lastSync = Date() }
        default:
            break
        }
    }

    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let pendings = syncEngine.state.pendingRecordZoneChanges
        guard !pendings.isEmpty else { return nil }
        let journal = pending
        let zone = zoneID
        let batch = await CKSyncEngine.RecordZoneChangeBatch(
            pendingChanges: pendings,
            recordProvider: { [weak self] rid in
                // recordProvider 是 @Sendable，构建需要主线程上的 Store
                await MainActor.run { [weak self] in
                    guard let self, let store = self.store,
                          let op = journal.ops.first(where: { $0.recordID(zone: zone) == rid }) else { return nil }
                    return self.buildRecord(for: op)
                }
            }
        )
        guard let batch else { return nil }
        // 已入批次的项移出日志并登记 inFlight
        let builtSaveIDs = Set(batch.recordsToSave.map { $0.recordID })
        let builtDeleteIDs = Set(batch.recordIDsToDelete)
        for op in pending.ops {
            let rid = op.recordID(zone: zoneID)
            if builtSaveIDs.contains(rid) || builtDeleteIDs.contains(rid) {
                inFlight[rid] = op
            }
        }
        pending.ops.removeAll { rid in
            let r = rid.recordID(zone: zoneID)
            return builtSaveIDs.contains(r) || builtDeleteIDs.contains(r)
        }
        savePendingToDisk()
        // 无法构建的挂起项（文献已被删除等）移出引擎队列，避免空转
        let stale = pendings.filter { p in
            let r: CKRecord.ID
            switch p {
            case .saveRecord(let id), .deleteRecord(let id): r = id
            }
            return !builtSaveIDs.contains(r) && !builtDeleteIDs.contains(r)
        }
        if !stale.isEmpty {
            syncEngine.state.remove(pendingRecordZoneChanges: stale)
            for p in stale {
                if case .saveRecord(let id) = p { pending.removeOps(matching: id, zone: zoneID) }
            }
            savePendingToDisk()
        }
        return batch
    }

    // MARK: 构建记录

    private func buildRecord(for op: SyncOp) -> CKRecord? {
        guard let store else { return nil }
        switch op {
        case .saveDoc(let id):
            guard let doc = store.data.docs[id] else { return nil }
            return Self.docRecord(id: id, doc: doc, pdfURL: store.pdfURL(id), zoneID: zoneID)
        case .saveReflow(let id):
            guard store.aiMeta[id] != nil else { return nil }
            return Self.reflowRecord(id: id, store: store, zoneID: zoneID)
        case .saveView(let id):
            guard let view = store.views.first(where: { $0.id == id }) else { return nil }
            return Self.viewRecord(view: view, zoneID: zoneID)
        case .saveOrder:
            let record = CKRecord(recordType: "meta", recordID: CKRecord.ID(recordName: SyncOp.metaRecordName, zoneID: zoneID))
            record["order"] = store.data.order
            record["modifiedAt"] = Date().timeIntervalSince1970 as NSNumber
            return record
        case .deleteDoc, .deleteReflow, .deleteView:
            return nil
        }
    }

    static func docRecord(id: String, doc: Doc, pdfURL: URL, zoneID: CKRecordZone.ID) -> CKRecord {
        let record = CKRecord(
            recordType: "doc",
            recordID: CKRecord.ID(recordName: SyncOp.recordName(prefix: "doc", key: id), zoneID: zoneID)
        )
        record["title"] = doc.title
        record["authors"] = doc.authors
        record["year"] = Int64(doc.year ?? 0)
        record["type"] = doc.type
        record["venue"] = doc.venue
        record["topics"] = doc.topics
        record["tags"] = doc.tags
        record["abstract"] = doc.abstract
        record["status"] = doc.status
        record["rating"] = Int64(doc.rating)
        record["favorite"] = doc.favorite ? Int64(1) : Int64(0)
        record["notes"] = doc.notes
        record["pages"] = Int64(doc.pages)
        record["modifiedAt"] = (doc.modifiedAt ?? 0) as NSNumber
        if FileManager.default.fileExists(atPath: pdfURL.path) {
            record["pdf"] = CKAsset(fileURL: pdfURL)
        }
        return record
    }

    static func reflowRecord(id: String, store: LibraryStore, zoneID: CKRecordZone.ID) -> CKRecord? {
        let htmlURL = store.cacheHTMLURL(id)
        guard let htmlData = try? Data(contentsOf: htmlURL) else { return nil }
        // HTML 落临时文件做 CKAsset（源路径会被后续重排覆盖，上传读取需要稳定内容）
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("sync-\(UUID().uuidString).html")
        try? htmlData.write(to: tmp, options: .atomic)
        let record = CKRecord(
            recordType: "reflow",
            recordID: CKRecord.ID(recordName: SyncOp.recordName(prefix: "reflow", key: id), zoneID: zoneID)
        )
        record["html"] = CKAsset(fileURL: tmp)
        record["meta"] = (try? Data(contentsOf: store.cacheMetaURL(id))) ?? Data()
        let figURLs = (try? FileManager.default.contentsOfDirectory(at: store.figsURL(id), includingPropertiesForKeys: nil)) ?? []
        record["figNames"] = figURLs.map { $0.lastPathComponent }
        record["figs"] = figURLs.map { CKAsset(fileURL: $0) }
        record["modifiedAt"] = (store.aiMeta[id]?.createdAt ?? Date().timeIntervalSince1970) as NSNumber
        return record
    }

    static func viewRecord(view: SavedView, zoneID: CKRecordZone.ID) -> CKRecord {
        let record = CKRecord(
            recordType: "view",
            recordID: CKRecord.ID(recordName: SyncOp.recordName(prefix: "view", key: view.id), zoneID: zoneID)
        )
        record["name"] = view.name
        record["state"] = (try? JSONEncoder().encode(view.state)) ?? Data()
        return record
    }

    // MARK: 应用远端变更

    private func applyFetched(_ e: CKSyncEngine.Event.FetchedRecordZoneChanges) {
        guard let store else { return }
        var touched = false
        for modification in e.modifications {
            let record = modification.record
            switch record.recordType {
            case "doc":
                applyDoc(record, store: store)
                touched = true
            case "reflow":
                applyReflow(record, store: store)
                touched = true
            case "view":
                applyView(record, store: store)
                touched = true
            case "meta":
                applyOrder(record, store: store)
                touched = true
            default:
                break
            }
        }
        for deletion in e.deletions {
            applyDeleted(deletion.recordID, store: store)
            touched = true
        }
        if touched { store.persist() }
    }

    private func applyDoc(_ record: CKRecord, store: LibraryStore) {
        guard let key = SyncOp.key(fromRecordName: record.recordID.recordName) else { return }
        let remote = Self.doc(from: record, id: key)
        if let local = store.data.docs[key] {
            if (remote.modifiedAt ?? 0) > (local.modifiedAt ?? 0) {
                store.data.docs[key] = remote
            } else {
                noteDocsChanged([key]) // 本地更新：推回覆盖
            }
        } else {
            store.data.docs[key] = remote
            if !store.data.order.contains(key) { store.data.order.append(key) }
        }
    }

    static func doc(from record: CKRecord, id: String) -> Doc {
        var doc = Doc(
            id: id,
            title: record["title"] as? String ?? "",
            authors: record["authors"] as? [String] ?? [],
            year: (record["year"] as? Int64).flatMap { $0 == 0 ? nil : Int($0) },
            type: record["type"] as? String ?? "paper",
            venue: record["venue"] as? String ?? "",
            topics: record["topics"] as? [String] ?? [],
            tags: record["tags"] as? [String] ?? [],
            abstract: record["abstract"] as? String ?? "",
            status: record["status"] as? String ?? "unread",
            rating: Int(record["rating"] as? Int64 ?? 0),
            favorite: (record["favorite"] as? Int64 ?? 0) == 1,
            notes: record["notes"] as? String ?? "",
            pages: Int(record["pages"] as? Int64 ?? 0)
        )
        doc.modifiedAt = (record["modifiedAt"] as? NSNumber)?.doubleValue
        return doc
    }

    private func applyReflow(_ record: CKRecord, store: LibraryStore) {
        guard let key = SyncOp.key(fromRecordName: record.recordID.recordName) else { return }
        guard let htmlAsset = record["html"] as? CKAsset,
              let htmlFileURL = htmlAsset.fileURL,
              let htmlData = try? Data(contentsOf: htmlFileURL) else { return }
        let localCreated = store.aiMeta[key]?.createdAt ?? 0
        let remoteModified = (record["modifiedAt"] as? NSNumber)?.doubleValue ?? 0
        if remoteModified < localCreated {
            noteReflowChanged(key) // 本地更新：推回
            return
        }
        do {
            try htmlData.write(to: store.cacheHTMLURL(key), options: .atomic)
            if let metaData = record["meta"] as? Data {
                try metaData.write(to: store.cacheMetaURL(key), options: .atomic)
            }
            let figDir = store.figsURL(key)
            try? FileManager.default.createDirectory(at: figDir, withIntermediateDirectories: true)
            if let names = record["figNames"] as? [String], let assets = record["figs"] as? [CKAsset] {
                for (i, asset) in assets.enumerated() where i < names.count {
                    guard let fileURL = asset.fileURL, let data = try? Data(contentsOf: fileURL) else { continue }
                    try? data.write(to: figDir.appendingPathComponent(names[i]), options: .atomic)
                }
            }
            if let metaData = try? Data(contentsOf: store.cacheMetaURL(key)),
               let meta = try? JSONDecoder().decode(AICacheMeta.self, from: metaData) {
                store.aiMeta[key] = meta
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func applyView(_ record: CKRecord, store: LibraryStore) {
        guard let key = SyncOp.key(fromRecordName: record.recordID.recordName),
              let name = record["name"] as? String,
              let stateData = record["state"] as? Data,
              let state = try? JSONDecoder().decode(ViewState.self, from: stateData) else { return }
        if let idx = store.views.firstIndex(where: { $0.id == key }) {
            store.views[idx].name = name
            store.views[idx].state = state
        } else {
            store.views.append(SavedView(id: key, name: name, state: state))
        }
    }

    private func applyOrder(_ record: CKRecord, store: LibraryStore) {
        guard let remoteOrder = record["order"] as? [String] else { return }
        let remoteModified = (record["modifiedAt"] as? NSNumber)?.doubleValue ?? 0
        guard remoteModified > pending.orderModifiedAt else { return }
        // 仅重排两端共有的 id；远端多出（本机已删）忽略，本机独有追加在后
        var merged = remoteOrder.filter { store.data.docs[$0] != nil }
        for id in store.data.order where !merged.contains(id) {
            merged.append(id)
        }
        store.data.order = merged
        pending.orderModifiedAt = remoteModified
        savePendingToDisk()
    }

    private func applyDeleted(_ rid: CKRecord.ID, store: LibraryStore) {
        let name = rid.recordName
        guard let key = SyncOp.key(fromRecordName: name) else { return }
        switch SyncOp.prefix(fromRecordName: name) {
        case "doc":
            guard store.data.docs[key] != nil else { return }
            store.data.docs.removeValue(forKey: key)
            store.data.order.removeAll { $0 == key }
            store.selection.remove(key)
            store.aiMeta.removeValue(forKey: key)
            try? FileManager.default.removeItem(at: store.pdfURL(key))
            try? FileManager.default.removeItem(at: store.cacheHTMLURL(key))
            try? FileManager.default.removeItem(at: store.cacheMetaURL(key))
            try? FileManager.default.removeItem(at: store.figsURL(key))
        case "reflow":
            try? FileManager.default.removeItem(at: store.cacheHTMLURL(key))
            try? FileManager.default.removeItem(at: store.cacheMetaURL(key))
            try? FileManager.default.removeItem(at: store.figsURL(key))
            store.aiMeta.removeValue(forKey: key)
        case "view":
            store.views.removeAll { $0.id == key }
            if store.activeViewID == key { store.activeViewID = nil }
        default:
            break
        }
    }

    private func handleSent(_ e: CKSyncEngine.Event.SentRecordZoneChanges) {
        if !e.savedRecords.isEmpty || !e.deletedRecordIDs.isEmpty {
            lastSync = Date()
            if phase == .working { phase = .idle }
        }
        for record in e.savedRecords { inFlight.removeValue(forKey: record.recordID) }
        for rid in e.deletedRecordIDs { inFlight.removeValue(forKey: rid) }
        for failed in e.failedRecordSaves {
            if let op = inFlight[failed.record.recordID] {
                enqueue(op) // 临时失败（过大、网络）重新入队
            }
        }
        for rid in e.failedRecordDeletes.keys {
            if let op = inFlight[rid] {
                enqueue(op)
            }
        }
    }
}
