import Foundation
import SwiftUI
import PDFKit
import Observation
import CryptoKit

struct Toast: Identifiable {
    let id = UUID()
    var msg: String
    var kind: Kind = .info
    /// SF Symbol；原型里部分提示带图标
    var icon: String?
    var undo: (() -> Void)?
    enum Kind { case info, danger, success }
}

@MainActor
@Observable
final class LibraryStore {
    var data = LibraryData(order: [], docs: [:])

    /// AI 元数据识别进行中的文献
    var aiAnalyzing: Set<String> = []
    /// G-30：最近一次 AI 编目失败的原因（用于待整理卡片的「失败 / 无 Key」状态）
    var aiFailed: [String: Error] = [:]
    /// T-A3 知识卡 AI 解读状态
    let glossState = CardGlossState()
    /// M4 矩阵抽取 / 综述状态
    let matrixRun = MatrixRunState()
    var toasts: [Toast] = []
    var aiMeta: [String: AICacheMeta] = [:]

    /// 每次删除一批：撤销只恢复对应的那一批（G-33：连同知识层快照）
    private struct DeletedBatch {
        var id = UUID()
        var docs: [(id: String, doc: Doc, index: Int)]
        var knowledge: KnowledgeStore.DocRemoval
    }
    private var trash: [DeletedBatch] = []
    /// V3 知识层（主题、知识卡、关系、矩阵、问答）
    let knowledge: KnowledgeStore
    /// T-D5：本机检索索引（不同步）
    let index: SearchIndex
    private var saveTask: Task<Void, Never>?
    /// 本次运行是否已读到过磁盘上的书库
    @ObservationIgnored private var libraryLoaded = false
    @ObservationIgnored var citationTask: Task<Void, Never>?

    let root: URL
    /// iCloud Drive 可用时以 iCloud 文件夹为工作目录（多端共享）；否则回退本机
    private(set) var isICloudRoot = false

    var pdfsDir: URL { root.appendingPathComponent("pdfs", isDirectory: true) }
    var cacheDir: URL { root.appendingPathComponent("cache", isDirectory: true) }
    var figsDir: URL { root.appendingPathComponent("figs", isDirectory: true) }
    var libraryURL: URL { root.appendingPathComponent("library.json") }
    var libraryBackupURL: URL { root.appendingPathComponent("library.v1.bak.json") }

    init() {
        let resolved = Self.resolveRoot()
        root = resolved.url
        isICloudRoot = resolved.iCloud
        let local = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Library", isDirectory: true)
        knowledge = KnowledgeStore(root: resolved.url, mirrorRoot: resolved.iCloud ? local : nil)
        index = SearchIndex(url: SearchIndex.defaultURL)
        bootstrap()
        knowledge.onCardsSaved = { [weak self] in
            guard let self else { return }
            self.index.scheduleRebuild(store: self)
        }
        load()
        prefetchAll()
        scheduleLibraryReload()
    }

    /// iCloud 里的 library.json 首次启动可能还是占位符，Data(contentsOf:) 会失败、
    /// 书库误显示为空。只在本轮确实没读到文献时，等文件落地后重读一次。
    private func scheduleLibraryReload() {
        guard data.order.isEmpty else { return }
        let url = libraryURL
        let fm = FileManager.default
        guard fm.isUbiquitousItem(at: url) else { return }
        try? fm.startDownloadingUbiquitousItem(at: url)
        Task { @MainActor [weak self] in
            for _ in 0..<15 {
                try? await Task.sleep(nanoseconds: 700_000_000)
                guard let self, self.data.order.isEmpty else { return }
                try? fm.startDownloadingUbiquitousItem(at: url)
                guard let raw = try? Data(contentsOf: url), !raw.isEmpty else { continue }
                self.load()
                return
            }
        }
    }

    /// iCloud Drive 的 Library 目录（容器 Documents 下，Files App 可见）
    private static func resolveRoot() -> (url: URL, iCloud: Bool) {
        let fm = FileManager.default
        // -resetStore（仅 UI 测试使用）：清空本机与 iCloud 容器中的资料库，保证种子状态可复现
        if ProcessInfo.processInfo.arguments.contains("-resetStore") {
            let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            try? fm.removeItem(at: docs.appendingPathComponent("Library", isDirectory: true))
            if let container = fm.url(forUbiquityContainerIdentifier: nil) {
                try? fm.removeItem(at: container.appendingPathComponent("Documents/Library", isDirectory: true))
            }
            UserDefaults.standard.removeObject(forKey: "readerPrefs")
            for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix("readerTranslation.") || key.hasPrefix("v3.highlights.") {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let local = docs.appendingPathComponent("Library", isDirectory: true)
        try? fm.createDirectory(at: local, withIntermediateDirectories: true)
        guard fm.ubiquityIdentityToken != nil,
              let container = fm.url(forUbiquityContainerIdentifier: nil) else {
            return (local, false)
        }
        let iCloud = container.appendingPathComponent("Documents/Library", isDirectory: true)
        try? fm.createDirectory(at: iCloud, withIntermediateDirectories: true)
        for sub in ["pdfs", "cache", "figs"] {
            try? fm.createDirectory(at: iCloud.appendingPathComponent(sub, isDirectory: true), withIntermediateDirectories: true)
            try? fm.createDirectory(at: local.appendingPathComponent(sub, isDirectory: true), withIntermediateDirectories: true)
        }

        let iCloudLib = iCloud.appendingPathComponent("library.json").path
        let localLib = local.appendingPathComponent("library.json").path
        let iCloudHas = fm.fileExists(atPath: iCloudLib)
        let localHas = fm.fileExists(atPath: localLib)

        func modDate(_ path: String) -> Date {
            (try? fm.attributesOfItem(atPath: path)[.modificationDate] as? Date) ?? nil ?? .distantPast
        }
        func copyMissing(_ from: URL, _ to: URL) {
            guard let items = try? fm.contentsOfDirectory(at: from, includingPropertiesForKeys: nil) else { return }
            for item in items {
                let target = to.appendingPathComponent(item.lastPathComponent)
                if !fm.fileExists(atPath: target.path) {
                    try? fm.copyItem(at: item, to: target)
                }
            }
        }

        if iCloudHas && localHas {
            // 双向补齐离线期间的改动；json 取较新者并同步回两端
            for sub in ["pdfs", "cache", "figs"] {
                copyMissing(local.appendingPathComponent(sub, isDirectory: true), iCloud.appendingPathComponent(sub, isDirectory: true))
                copyMissing(iCloud.appendingPathComponent(sub, isDirectory: true), local.appendingPathComponent(sub, isDirectory: true))
            }
            for f in ["library.json"] {
                let a = local.appendingPathComponent(f)
                let b = iCloud.appendingPathComponent(f)
                if !fm.fileExists(atPath: a.path) { try? fm.copyItem(at: b, to: a); continue }
                if !fm.fileExists(atPath: b.path) { try? fm.copyItem(at: a, to: b); continue }
                if modDate(a.path) > modDate(b.path) {
                    try? fm.removeItem(at: b); try? fm.copyItem(at: a, to: b)
                } else if modDate(b.path) > modDate(a.path) {
                    try? fm.removeItem(at: a); try? fm.copyItem(at: b, to: a)
                }
            }
        } else if localHas && !iCloudHas {
            // 首次迁移：本机已有资料库 → 上移 iCloud
            for sub in ["pdfs", "cache", "figs"] {
                copyMissing(local.appendingPathComponent(sub, isDirectory: true), iCloud.appendingPathComponent(sub, isDirectory: true))
            }
            for f in ["library.json"] {
                if fm.fileExists(atPath: local.appendingPathComponent(f).path) {
                    try? fm.copyItem(at: local.appendingPathComponent(f), to: iCloud.appendingPathComponent(f))
                }
            }
            // 旧 CloudKit 同步的残留物一并清除
            try? fm.removeItem(at: local.appendingPathComponent("sync-pending.json"))
            try? fm.removeItem(at: local.appendingPathComponent("sync-state.bin"))
        } else if iCloudHas {
            // iCloud 有、本机空：镜像到本地作离线兜底
            for sub in ["pdfs", "cache", "figs"] {
                copyMissing(iCloud.appendingPathComponent(sub, isDirectory: true), local.appendingPathComponent(sub, isDirectory: true))
            }
            for f in ["library.json"] {
                if fm.fileExists(atPath: iCloud.appendingPathComponent(f).path) {
                    try? fm.copyItem(at: iCloud.appendingPathComponent(f), to: local.appendingPathComponent(f))
                }
            }
        }
        return (iCloud, true)
    }

    private func prefetchAll() {
        let fm = FileManager.default
        for dir in [pdfsDir, cacheDir, figsDir] {
            if let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                for item in items where !item.hasDirectoryPath {
                    try? fm.startDownloadingUbiquitousItem(at: item)
                }
            }
        }
    }

    private func bootstrap() {
        let fm = FileManager.default
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        for dir in [pdfsDir, cacheDir, figsDir] {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        guard !fm.fileExists(atPath: libraryURL.path) else { return }
        // 文献永不打包：bundle 只带 katex 字体；DEBUG 下可用 FLIB_SEED_DIR 从磁盘目录 seed
        var seed: URL?
        #if DEBUG
        if let dir = ProcessInfo.processInfo.environment["FLIB_SEED_DIR"] {
            seed = URL(fileURLWithPath: dir, isDirectory: true)
        }
        #endif
        if seed == nil {
            seed = Bundle.main.resourceURL?.appendingPathComponent("Seed", isDirectory: true)
        }
        guard let seed, fm.fileExists(atPath: seed.appendingPathComponent("seed.json").path) else { return }
        try? fm.copyItem(at: seed.appendingPathComponent("seed.json"), to: libraryURL)
        #if DEBUG
        // UI 测试种子可以带知识层（主题、卡片、矩阵、对话）
        let seedKnowledge = seed.appendingPathComponent("knowledge", isDirectory: true)
        if fm.fileExists(atPath: seedKnowledge.path) {
            let dst = root.appendingPathComponent("knowledge", isDirectory: true)
            try? fm.removeItem(at: dst)
            try? fm.copyItem(at: seedKnowledge, to: dst)
            knowledge.io.bootstrap()
            knowledge.reload()
        }
        #endif
        for sub in ["pdfs", "cache", "figs"] {
            let src = seed.appendingPathComponent(sub, isDirectory: true)
            let dst = root.appendingPathComponent(sub, isDirectory: true)
            if let items = try? fm.contentsOfDirectory(at: src, includingPropertiesForKeys: nil) {
                for item in items {
                    let target = dst.appendingPathComponent(item.lastPathComponent)
                    if !fm.fileExists(atPath: target.path) {
                        try? fm.copyItem(at: item, to: target)
                    }
                }
            }
        }
    }

    private func load() {
        if let raw = try? Data(contentsOf: libraryURL),
           let decoded = try? JSONDecoder().decode(LibraryData.self, from: raw) {
            data = decoded
            libraryLoaded = true
            for key in data.order { data.docs[key]?.id = key }
            for (key, _) in data.docs where !data.order.contains(key) {
                data.docs[key]?.id = key
            }
            migrateIfNeeded(raw: raw)
        } else if let raw = try? Data(contentsOf: libraryURL), !raw.isEmpty {
            // 读不懂的书库文件：先留一份，避免之后的保存把它覆盖掉
            let backup = root.appendingPathComponent("library.unreadable-\(AtlasLayout.stableHash(String(decoding: raw, as: UTF8.self))).json")
            if !FileManager.default.fileExists(atPath: backup.path) { try? raw.write(to: backup, options: .atomic) }
        }
        refreshAllMeta()
        index.scheduleRebuild(store: self)
        refreshCitations()
    }

    /// T-D9：旧库升级到 schemaVersion 2。升级前把原文件备份为 library.v1.bak.json（只备份一次）。
    private func migrateIfNeeded(raw: Data) {
        let result = KnowledgeMigration.migrate(data, existing: knowledge.topics)
        guard result.changed else { return }
        if KnowledgeMigration.needsBackup(data), !FileManager.default.fileExists(atPath: libraryBackupURL.path) {
            try? raw.write(to: libraryBackupURL, options: .atomic)
        }
        data = result.data
        if result.topics != knowledge.topics { knowledge.replaceTopics(result.topics) }
        persist()
    }

    func refreshAllMeta() {
        aiMeta = [:]
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: nil) else { return }
        for url in items where url.pathExtension == "json" {
            let id = url.deletingPathExtension().lastPathComponent
            if let raw = try? Data(contentsOf: url),
               let meta = try? JSONDecoder().decode(AICacheMeta.self, from: raw) {
                aiMeta[id] = meta
            }
        }
    }

    /// 进入后台前立即写出防抖中的改动
    func flushNow() {
        if saveTask != nil { saveNow() }
        knowledge.flushAll()
    }

    func persist() {
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard let self, !Task.isCancelled else { return }
            self.saveNow()
        }
    }

    private func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        if !libraryLoaded, FileManager.default.fileExists(atPath: libraryURL.path) || KnowledgeFileIO.isPlaceholder(libraryURL) {
            // 启动时没读到书库（iCloud 还没下载完）就有了新改动：先等它落地并并入，不能直接覆盖
            guard !KnowledgeFileIO.isPlaceholder(libraryURL) else {
                try? FileManager.default.startDownloadingUbiquitousItem(at: libraryURL)
                saveTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard let self, !Task.isCancelled else { return }
                    self.saveNow()
                }
                return
            }
            mergeLibraryFromDisk()
        }
        libraryLoaded = true
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let raw = try? enc.encode(data) { try? raw.write(to: libraryURL, options: .atomic) }
        // 文献元数据变了：增量更新本机检索索引（按签名跳过未变的文献）
        index.scheduleRebuild(store: self)
    }

    /// 把磁盘上已有、内存里没有的文献补进来
    private func mergeLibraryFromDisk() {
        guard let raw = try? Data(contentsOf: libraryURL), let disk = try? JSONDecoder().decode(LibraryData.self, from: raw) else { return }
        for id in disk.order where data.docs[id] == nil {
            guard var doc = disk.docs[id] else { continue }
            doc.id = id
            data.docs[id] = doc
            data.order.append(id)
        }
        let result = KnowledgeMigration.migrate(data, existing: knowledge.topics)
        data = result.data
        if result.topics != knowledge.topics { knowledge.replaceTopics(result.topics) }
    }

    func pdfURL(_ id: String) -> URL { pdfsDir.appendingPathComponent(id) }
    func cacheHTMLURL(_ id: String) -> URL { cacheDir.appendingPathComponent(id + ".html") }
    func cacheMetaURL(_ id: String) -> URL { cacheDir.appendingPathComponent(id + ".json") }
    func figsURL(_ id: String) -> URL { figsDir.appendingPathComponent(id, isDirectory: true) }
    func pageTranslationURL(_ id: String, page: Int) -> URL {
        cacheDir.appendingPathComponent("pages", isDirectory: true)
            .appendingPathComponent(id, isDirectory: true)
            .appendingPathComponent("p\(page).json")
    }
    func reflowTranslationURL(_ id: String, signature: String) -> URL {
        cacheDir.appendingPathComponent("translations", isDirectory: true)
            .appendingPathComponent(id, isDirectory: true)
            .appendingPathComponent(signature + ".json")
    }

    func fileSize(_ id: String) -> Int64 {
        (try? FileManager.default.attributesOfItem(atPath: pdfURL(id).path)[.size] as? Int64) ?? 0
    }

    var totalBytes: Int64 { data.order.reduce(0) { $0 + fileSize($1) } }

    // MARK: - 变更

    func update(_ id: String, _ mutate: (inout Doc) -> Void) {
        guard var doc = data.docs[id] else { return }
        let before = doc
        mutate(&doc)
        syncTopicFields(&doc, before: before)
        doc.modifiedAt = Date().timeIntervalSince1970
        data.docs[id] = doc
        persist()
    }

    /// T-D1：主题 id 与旧字段 `topics`（主题名）保持同步，旧版 App 回滚后仍能看到主题
    private func syncTopicFields(_ doc: inout Doc, before: Doc) {
        if doc.topicIds != before.topicIds {
            doc.topics = (doc.topicIds ?? []).compactMap { knowledge.topic($0)?.name }
        } else if doc.topics != before.topics {
            doc.topicIds = doc.topics.map { knowledge.createTopic(named: $0).id }
        }
    }

    func topics(of doc: Doc) -> [Topic] {
        (doc.topicIds ?? []).compactMap { knowledge.topic($0) }
    }

    func docs(inTopic topicId: String) -> [Doc] {
        data.order.compactMap { data.docs[$0] }.filter { ($0.topicIds ?? []).contains(topicId) }
    }

    /// 待整理队列（不含「稍后」）
    var pendingDocs: [Doc] {
        data.order.compactMap { data.docs[$0] }.filter { $0.triageStatus == .pending }
    }

    var laterDocs: [Doc] {
        data.order.compactMap { data.docs[$0] }.filter { $0.triageStatus == .later }
    }

    /// 接受归档：写入主题并把待整理状态改为已接受
    func fileDoc(_ id: String, topicId: String) {
        update(id) { d in
            var ids = d.topicIds ?? []
            if !ids.contains(topicId) { ids.append(topicId) }
            d.topicIds = ids
            d.triage = Triage(status: .accepted, suggestedTopicId: d.triage?.suggestedTopicId,
                              confidence: d.triage?.confidence, reason: d.triage?.reason, decidedAt: nowStamp())
        }
    }

    func setTriage(_ id: String, _ status: TriageStatus) {
        update(id) { d in
            var t = d.triage ?? Triage(status: status)
            t.status = status
            t.decidedAt = nowStamp()
            d.triage = t
        }
    }

    // MARK: - 阅读状态（自动推导 + 人工标记）

    /// 打开阅读器即视为「阅读中」，并置顶到书库
    func markOpened(_ id: String) {
        guard data.docs[id] != nil else { return }
        update(id) { $0.lastOpenedAt = Date().timeIntervalSince1970 }
    }

    /// 「已读」是唯一需要人工操作的状态
    func setRead(_ id: String, _ read: Bool) {
        guard let doc = data.docs[id], (doc.status == ReadStatus.read.rawValue) != read else { return }
        update(id) { $0.status = read ? ReadStatus.read.rawValue : ReadStatus.unread.rawValue }
    }

    /// 进度只增不减，取阅读过程中到达过的最远处
    func setProgress(_ id: String, _ value: Double) {
        let v = min(1, max(0, value))
        guard let doc = data.docs[id], v > (doc.progress ?? 0) + 0.005 else { return }
        update(id) { $0.progress = v }
    }

    func delete(_ ids: [String]) {
        let removed = ids.compactMap { id -> (String, Doc, Int)? in
            guard let doc = data.docs[id], let idx = data.order.firstIndex(of: id) else { return nil }
            return (id, doc, idx)
        }
        guard !removed.isEmpty else { return }
        let batch = DeletedBatch(docs: removed.map { (id: $0.0, doc: $0.1, index: $0.2) },
                                 knowledge: knowledge.handleDocsDeleted(removed.map(\.0)))
        trash.append(batch)
        for (id, _, _) in removed {
            data.docs.removeValue(forKey: id)
            data.order.removeAll { $0 == id }
        }
        persist()
        let names = removed.count == 1 ? "「\(removed[0].1.title)」" : String(localized: "\(removed.count) papers")
        toast(String(localized: "Deleted \(names)"), kind: .danger, undo: { [weak self] in self?.undoDelete(batch.id) })
    }

    private func undoDelete(_ batchID: UUID) {
        guard let i = trash.firstIndex(where: { $0.id == batchID }) else { return }
        let batch = trash.remove(at: i)
        knowledge.undoDocRemoval(batch.knowledge)
        for (id, doc, idx) in batch.docs.sorted(by: { $0.index < $1.index }) {
            data.docs[id] = doc
            data.order.insert(id, at: min(idx, data.order.count))
        }
        persist()
        toast(String(localized: "Deleted papers restored"), kind: .success)
    }

    // MARK: - 导入

    /// iCloud Drive 里的 PDF 经常只是占位符（未下载到本地），直接交给 PDFKit 会返回 nil。
    /// 先并行触发下载，再异步等待文件落地，避免主线程阻塞或静默报「无法读取 PDF」。
    func importPDFs(_ urls: [URL], onImported: (([String]) -> Void)? = nil) {
        let fm = FileManager.default
        let sources = urls.map { Self.logicalURL(for: $0) }
        // 立刻取得安全作用域访问权，并在整个异步下载 / 读取过程中保持
        var scoped: [URL] = []
        for url in urls where url.startAccessingSecurityScopedResource() { scoped.append(url) }
        let pending = sources.filter { !Self.isLocalPDF($0) }
        for url in pending { try? fm.startDownloadingUbiquitousItem(at: url) }
        if !pending.isEmpty { toast(String(localized: "Preparing \(pending.count) PDFs (downloading from iCloud)…")) }
        Task { @MainActor [weak self] in
            defer { for url in scoped { url.stopAccessingSecurityScopedResource() } }
            await self?.importPDFsAsync(sources, onImported: onImported)
        }
    }

    /// PDF 首页首行常是 arXiv 编号、期刊页眉或日期，直接拿来当标题会很难看。
    /// 跳过这类元数据行，并把被 PDF 换行拆开的标题续行拼回去。
    private static func extractTitle(from text: String, fallback: String) -> String {
        let lines = text
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        for index in lines.indices.prefix(12) {
            let line = lines[index]
            let lower = line.lowercased()
            let isMeta = lower.hasPrefix("arxiv:") || lower.hasPrefix("doi:")
                || lower.hasPrefix("http") || lower.hasPrefix("www.")
                || lower.hasPrefix("issn") || lower.hasPrefix("submitted")
                || lower.hasPrefix("received") || line.hasPrefix("©")
            if isMeta || line.count < 8 { continue }
            var title = String(line.prefix(120))
            if index + 1 < lines.count {
                let next = lines[index + 1]
                if let first = next.first, first.isLowercase,
                   let last = title.last, !".;:!".contains(last),
                   next.count > 2, next.count < 80 {
                    title += " " + next
                }
            }
            return TitleCleanup.clean(title)
        }
        return TitleCleanup.clean(fallback)
    }

    /// 其他 App「用…打开」投递的 PDF 由系统复制到 Documents/Inbox，导入成功后清掉副本
    private static func cleanupInbox(_ url: URL) {
        guard url.standardizedFileURL.path.contains("/Documents/Inbox/") else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// 被系统清退的 iCloud 文件会暴露成 `.xxx.pdf.icloud` 占位路径，需换回逻辑路径才能读。
    private static func logicalURL(for url: URL) -> URL {
        let name = url.lastPathComponent
        guard name.hasPrefix("."), url.pathExtension.lowercased() == "icloud" else { return url }
        let logical = String((name as NSString).deletingPathExtension.dropFirst())
        guard !logical.isEmpty else { return url }
        return url.deletingLastPathComponent().appendingPathComponent(logical)
    }

    private static func isLocalPDF(_ url: URL) -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return false }
        guard fm.isUbiquitousItem(at: url) else { return true }
        let values = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
        guard let status = values?.ubiquitousItemDownloadingStatus else { return true }
        return status == .current || status == .downloaded
    }

    /// 被清退的文件会在同目录留下 `.xxx.pdf.icloud` 占位文件，
    /// 用来识别「不属于本 App 容器、但确实还在 iCloud 上」的文件。
    private static func hasICloudPlaceholder(for url: URL) -> Bool {
        let placeholder = url.deletingLastPathComponent()
            .appendingPathComponent("." + url.lastPathComponent + ".icloud")
        return FileManager.default.fileExists(atPath: placeholder.path)
    }

    private func waitForLocalPDF(_ url: URL) async -> Bool {
        let fm = FileManager.default
        if Self.isLocalPDF(url) { return true }
        try? fm.startDownloadingUbiquitousItem(at: url)
        // 从 Files App 选来的 iCloud 文件不一定属于本 App 的容器，
        // 因此不只用 isUbiquitousItem 判断；统一等文件真正落地，明显无效的本地路径只短等
        let onICloud = fm.isUbiquitousItem(at: url) || Self.hasICloudPlaceholder(for: url)
        let timeout: TimeInterval = onICloud ? 45 : 8
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if Self.isLocalPDF(url) { return true }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        return Self.isLocalPDF(url)
    }

    private func importPDFsAsync(_ sources: [URL], onImported: (([String]) -> Void)?) async {
        let fm = FileManager.default
        try? fm.createDirectory(at: pdfsDir, withIntermediateDirectories: true)
        var added = 0
        var addedNames: [String] = []
        var failed = 0
        for source in sources {
            guard await waitForLocalPDF(source) else { failed += 1; continue }
            // 下载刚落地时可能读到半成品，给 PDFKit 几次重试
            var pdf: PDFDocument?
            for _ in 0..<3 {
                pdf = PDFDocument(url: source)
                if pdf != nil { break }
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
            guard let pdf else { failed += 1; continue }
            var name = source.lastPathComponent
            if data.docs[name] != nil {
                name = UUID().uuidString.prefix(8) + "-" + name
            }
            let dest = pdfsDir.appendingPathComponent(name)
            do {
                try fm.copyItem(at: source, to: dest)
            } catch {
                // iCloud 文件刚下载完时 copyItem 偶发失败，退回按字节写入
                guard let raw = try? Data(contentsOf: source) else { failed += 1; continue }
                do { try raw.write(to: dest, options: .atomic) }
                catch { failed += 1; continue }
            }
            let text = (0..<min(2, pdf.pageCount)).compactMap { pdf.page(at: $0)?.string }.joined(separator: "\n")
            let title = Self.extractTitle(from: text, fallback: name)
            let yearRange = text.range(of: "(19|20)\\d{2}", options: .regularExpression)
            let year = yearRange.flatMap { Int(text[$0]) }
            let doc = Doc(
                id: name, title: title, authors: [], year: year, type: "paper",
                venue: "", topics: [], tags: [], abstract: "",
                status: "unread", rating: 0, favorite: false, notes: "", pages: pdf.pageCount
            )
            var pending = doc
            pending.topicIds = []
            pending.triage = Triage(status: .pending)
            data.docs[name] = pending
            data.order.insert(name, at: 0)
            addedNames.append(name)
            added += 1
            Self.cleanupInbox(source)
        }
        if added > 0 {
            persist()
            toast(failed == 0 ? String(localized: "Imported \(added) papers")
                  : String(localized: "Imported \(added) papers. \(failed) files couldn't be read (iCloud may still be downloading)."),
                  kind: failed == 0 ? .success : .info)
            // 从其他 App「用…打开」进来时，导入完成即打开该文献
            onImported?(addedNames)
            // AI 立即编目：体裁分类 / 研究主题 / 关键词 / 中文摘要
            Task { @MainActor in
                await AIService.analyzeBatch(ids: addedNames, store: self)
            }
        } else {
            toast(String(localized: "Import failed: the PDF can't be read. The iCloud file may not have finished downloading. Try again later."), kind: .danger)
        }
    }

    // MARK: - 从网页链接导入

    /// 网页 / 公众号文章保存为文献：文字版 PDF 归档 + 离线阅读 HTML + 本地图片
    func importWebArticle(_ article: WebArticle, completion: ((String?) -> Void)? = nil) {
        if let existing = data.docs.values.first(where: { $0.sourceURL == article.url }) {
            toast(String(localized: "This link is already in your library: \(existing.title)"), kind: .info)
            completion?(existing.id)
            return
        }
        toast(String(localized: "Saving text and images for offline use…"))
        Task { @MainActor [weak self] in
            guard let self else { completion?(nil); return }
            do {
                let id = try await self.saveWebArticle(article)
                completion?(id)
            } catch {
                self.toast(String(localized: "Import failed: \(error.localizedDescription)"), kind: .danger)
                completion?(nil)
            }
        }
    }

    /// 稳定 ID：同一链接始终映射到同一文件名
    private static func webDocID(_ url: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(url.utf8))
            .map { String(format: "%02x", $0) }.joined()
        return "web-" + String(digest.prefix(10)) + ".pdf"
    }

    private func saveWebArticle(_ article: WebArticle) async throws -> String {
        let fm = FileManager.default
        for dir in [pdfsDir, cacheDir, figsDir] {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let id = Self.webDocID(article.url)
        let localized = await WebImporter.localizeImages(
            in: article.bodyHTML, id: id, figsDir: figsDir,
            referer: article.isWeChat ? "https://mp.weixin.qq.com/" : article.url)
        let (pdf, pages) = try WebImporter.pdfData(article)
        do { try pdf.write(to: pdfURL(id), options: .atomic) }
        catch { throw WebImportError.pdf }

        let body = Self.webReadingBody(article: article, html: localized.html)
        let refs = localized.names.map { AICacheMeta.FigRef(name: $0, w: nil, h: nil) }
        let meta = AICacheMeta(
            v: 1, model: "web-import", createdAt: Date().timeIntervalSince1970 * 1000,
            chunks: 1, pages: pages, chars: article.plainText.count,
            truncated: false, figs: refs.isEmpty ? [:] : ["1": refs])
        writeCache(id, html: body, meta: meta)

        var doc = Doc(
            id: id, title: article.title,
            authors: article.author.isEmpty ? [] : [article.author],
            year: article.year, type: "web", venue: article.site,
            topics: [], tags: [], abstract: String(article.plainText.prefix(400)),
            status: "unread", rating: 0, favorite: false, notes: "", pages: pages,
            publisher: article.site, publishedDate: article.publishedDate,
            sourceURL: article.url
        )
        doc.modifiedAt = Date().timeIntervalSince1970 * 1000
        doc.topicIds = []
        doc.triage = Triage(status: .pending)
        data.docs[id] = doc
        data.order.insert(id, at: 0)
        persist()
        toast(String(localized: "Saved “\(article.title)” to your library"), kind: .success)
        // 第一层编目 + 第二层归纳沿用现有管线（从归档 PDF 取文本）
        Task { @MainActor in
            await AIService.analyzeBatch(ids: [id], store: self)
        }
        return id
    }

    private static func webReadingBody(article: WebArticle, html: String) -> String {
        let link = article.url
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
        return html + "<p class=\"web-source\">\(String(localized: "Original link: "))<a href=\"\(link)\">\(link)</a></p>"
    }

    // MARK: - AI 缓存

    func cachedHTML(_ id: String) -> String? {
        try? String(contentsOf: cacheHTMLURL(id), encoding: .utf8)
    }

    func deleteCache(_ id: String) {
        try? FileManager.default.removeItem(at: cacheHTMLURL(id))
        try? FileManager.default.removeItem(at: cacheMetaURL(id))
        try? FileManager.default.removeItem(at: figsURL(id))
        try? FileManager.default.removeItem(at: cacheDir.appendingPathComponent("translations/\(id)", isDirectory: true))
        aiMeta.removeValue(forKey: id)
    }

    func writeCache(_ id: String, html: String, meta: AICacheMeta) {
        try? html.write(to: cacheHTMLURL(id), atomically: true, encoding: .utf8)
        if let raw = try? JSONEncoder().encode(meta) {
            try? raw.write(to: cacheMetaURL(id), options: .atomic)
        }
        let keep = Set(meta.figs.values.flatMap { $0.map(\.name) })
        if let items = try? FileManager.default.contentsOfDirectory(at: figsURL(id), includingPropertiesForKeys: nil) {
            for item in items where !keep.contains(item.lastPathComponent) {
                try? FileManager.default.removeItem(at: item)
            }
        }
        aiMeta[id] = meta
    }

    // MARK: - Toast

    func toast(_ msg: String, kind: Toast.Kind = .info, icon: String? = nil, undo: (() -> Void)? = nil) {
        var t = Toast(msg: msg, kind: kind, icon: icon, undo: nil)
        let id = t.id
        // 点「撤销」后同时收起这条提示，避免重复撤销
        t.undo = undo.map { action in { [weak self] in
            action()
            self?.toasts.removeAll { $0.id == id }
        } }
        toasts.append(t)
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: undo == nil ? 3_200_000_000 : 6_000_000_000)
            self?.toasts.removeAll { $0.id == t.id }
        }
    }
}