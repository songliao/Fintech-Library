import Foundation
import SwiftUI
import PDFKit
import Observation

struct Toast: Identifiable {
    let id = UUID()
    var msg: String
    var kind: Kind = .info
    var undo: (() -> Void)?
    enum Kind { case info, danger, success }
}

@MainActor
@Observable
final class LibraryStore {
    var data = LibraryData(order: [], docs: [:])

    var query = ""
    var libraryType = "all"
    var browseType = "all"
    var browseTopic = "all"
    var browseTag = "all"
    var sort: SortKey = .openedDesc
    var layout = "grid"

    var selecting = false
    var selection = Set<String>()
    /// AI 元数据识别进行中的文献
    var aiAnalyzing: Set<String> = []
    var toasts: [Toast] = []
    var aiMeta: [String: AICacheMeta] = [:]

    private var trash: [(id: String, doc: Doc, index: Int)] = []
    private var saveTask: Task<Void, Never>?

    let root: URL
    /// iCloud Drive 可用时以 iCloud 文件夹为工作目录（多端共享）；否则回退本机
    private(set) var isICloudRoot = false

    var pdfsDir: URL { root.appendingPathComponent("pdfs", isDirectory: true) }
    var cacheDir: URL { root.appendingPathComponent("cache", isDirectory: true) }
    var figsDir: URL { root.appendingPathComponent("figs", isDirectory: true) }
    var libraryURL: URL { root.appendingPathComponent("library.json") }

    init() {
        let resolved = Self.resolveRoot()
        root = resolved.url
        isICloudRoot = resolved.iCloud
        bootstrap()
        load()
        prefetchAll()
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
            for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix("readerTranslation.") {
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
            for key in data.order { data.docs[key]?.id = key }
            for (key, _) in data.docs where !data.order.contains(key) {
                data.docs[key]?.id = key
            }
        }
        refreshAllMeta()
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

    func persist() {
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard let self, !Task.isCancelled else { return }
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let raw = try? enc.encode(self.data) { try? raw.write(to: self.libraryURL, options: .atomic) }
        }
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

    // MARK: - 过滤与排序

    private func sorted(_ ids: [String]) -> [Doc] {
        var docs = ids.compactMap { data.docs[$0] }
        switch sort {
        case .openedDesc:
            // 最近打开的排最前；未打开过的保持原有自定义顺序
            let rank = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
            docs.sort { a, b in
                let ta = a.lastOpenedAt ?? 0
                let tb = b.lastOpenedAt ?? 0
                if ta != tb { return ta > tb }
                return (rank[a.id] ?? 0) < (rank[b.id] ?? 0)
            }
        case .manual: break
        case .addedDesc: docs.reverse()
        case .yearDesc: docs.sort { ($0.year ?? 0) > ($1.year ?? 0) }
        case .yearAsc: docs.sort { ($0.year ?? 9999) < ($1.year ?? 9999) }
        case .title: docs.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .pagesDesc: docs.sort { $0.pages > $1.pages }
        case .sizeDesc: docs.sort { fileSize($0.id) > fileSize($1.id) }
        case .ratingDesc: docs.sort { $0.rating > $1.rating }
        }
        return docs
    }

    var filtered: [Doc] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return sorted(data.order) }
        return sorted(data.order.filter { id in
            guard let d = data.docs[id] else { return false }
            let hay = [d.title, d.authorLine, d.venue, d.abstract, d.abstractZh ?? "", d.topics.joined(separator: " "), d.tags.joined(separator: " "),
                       d.doi ?? "", d.publisher ?? "", d.publishedDate ?? "", d.sourceURL ?? ""]
                .joined(separator: " ").lowercased()
            return hay.contains(q)
        })
    }

    var libraryDocuments: [Doc] {
        sorted(data.order.filter {
            libraryType == "all" || data.docs[$0]?.type == libraryType
        })
    }

    private var typeDocuments: [Doc] {
        data.order.compactMap { data.docs[$0] }.filter { browseType == "all" || $0.type == browseType }
    }

    private var topicDocuments: [Doc] {
        typeDocuments.filter { browseTopic == "all" || $0.topics.contains(browseTopic) }
    }

    var browseDocuments: [Doc] {
        sorted(topicDocuments.filter { browseTag == "all" || $0.tags.contains(browseTag) }.map(\.id))
    }

    var hasSearchFilter: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }
    var hasLibraryFilter: Bool { libraryType != "all" }
    var hasBrowseFilter: Bool { browseType != "all" || browseTopic != "all" || browseTag != "all" }

    func clearSearch() { query = "" }
    func clearLibraryFilter() { libraryType = "all" }
    func clearBrowseFilters() {
        browseType = "all"
        browseTopic = "all"
        browseTag = "all"
    }

    func selectLibraryType(_ type: String) {
        libraryType = libraryType == type ? "all" : type
    }

    func selectBrowseType(_ type: String) {
        browseType = browseType == type ? "all" : type
        let validTopics = Set(typeDocuments.flatMap(\.topics))
        if browseTopic != "all" && !validTopics.contains(browseTopic) { browseTopic = "all" }
        let validTags = Set(topicDocuments.flatMap(\.tags))
        if browseTag != "all" && !validTags.contains(browseTag) { browseTag = "all" }
    }

    func selectBrowseTopic(_ topic: String) {
        browseTopic = browseTopic == topic ? "all" : topic
        let validTags = Set(topicDocuments.flatMap(\.tags))
        if browseTag != "all" && !validTags.contains(browseTag) { browseTag = "all" }
    }

    func selectBrowseTag(_ tag: String) {
        browseTag = browseTag == tag ? "all" : tag
    }

    var browseTypes: [(key: String, count: Int)] {
        DocType.allCases.map { type in
            (key: type.rawValue, count: data.order.filter { data.docs[$0]?.type == type.rawValue }.count)
        }
    }

    var allTopics: [(key: String, count: Int)] { aggregate(\.topics, in: data.order.compactMap { data.docs[$0] }) }
    var allTags: [(key: String, count: Int)] { aggregate(\.tags, in: data.order.compactMap { data.docs[$0] }) }
    var browseTopics: [(key: String, count: Int)] { aggregate(\.topics, in: typeDocuments) }
    var browseTags: [(key: String, count: Int)] { aggregate(\.tags, in: topicDocuments) }

    private func aggregate(_ keyPath: KeyPath<Doc, [String]>, in docs: [Doc]) -> [(key: String, count: Int)] {
        var counts: [String: Int] = [:]
        for doc in docs {
            for item in doc[keyPath: keyPath] { counts[item, default: 0] += 1 }
        }
        return counts.map { ($0.key, $0.value) }
            .sorted { $0.count == $1.count ? $0.key < $1.key : $0.count > $1.count }
    }

    // MARK: - 变更

    func update(_ id: String, _ mutate: (inout Doc) -> Void) {
        guard var doc = data.docs[id] else { return }
        mutate(&doc)
        doc.modifiedAt = Date().timeIntervalSince1970
        data.docs[id] = doc
        persist()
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
        trash.append(contentsOf: removed)
        for (id, _, _) in removed {
            data.docs.removeValue(forKey: id)
            data.order.removeAll { $0 == id }
            selection.remove(id)
        }
        persist()
        let names = removed.count == 1 ? "「\(removed[0].1.title)」" : "\(removed.count) 篇文献"
        toast("已删除 \(names)", kind: .danger, undo: { [weak self] in self?.undoDelete() })
    }

    func undoDelete() {
        guard !trash.isEmpty else { return }
        let batch = trash
        trash = []
        for (id, doc, idx) in batch.sorted(by: { $0.index < $1.index }) {
            data.docs[id] = doc
            data.order.insert(id, at: min(idx, data.order.count))
        }
        persist()
        toast("已恢复删除的文献", kind: .success)
    }

    func moveFiltered(from: IndexSet, to: Int, in filteredIDs: [String]) {
        let moving = from.map { filteredIDs[$0] }
        var rest = filteredIDs
        for id in moving { rest.removeAll { $0 == id } }
        let anchor = to < filteredIDs.count ? filteredIDs[to] : nil
        var order = data.order
        for id in moving { order.removeAll { $0 == id } }
        let insertAt: Int
        if let anchor, let idx = order.firstIndex(of: anchor) {
            insertAt = idx
        } else {
            insertAt = order.count
        }
        order.insert(contentsOf: moving, at: insertAt)
        data.order = order
        persist()
    }

    func bulkSet(status: String? = nil, favorite: Bool? = nil) {
        for id in selection {
            update(id) { doc in
                if let status { doc.status = status }
                if let favorite { doc.favorite = favorite }
            }
        }
        let n = selection.count
        selection = []
        selecting = false
        toast("已更新 \(n) 篇文献", kind: .success)
    }

    // MARK: - 导入



    func importPDFs(_ urls: [URL]) {
        var added = 0
        var addedNames: [String] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let pdf = PDFDocument(url: url) else { continue }
            var name = url.lastPathComponent
            if data.docs[name] != nil {
                name = UUID().uuidString.prefix(8) + "-" + name
            }
            let dest = pdfsDir.appendingPathComponent(name)
            do {
                try FileManager.default.copyItem(at: url, to: dest)
            } catch { continue }
            let text = (0..<min(2, pdf.pageCount)).compactMap { pdf.page(at: $0)?.string }.joined(separator: "\n")
            let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.count > 6 }
            let title = lines.first.map { String($0.prefix(120)) } ?? name
            let yearRange = text.range(of: "(19|20)\\d{2}", options: .regularExpression)
            let year = yearRange.flatMap { Int(text[$0]) }
            let doc = Doc(
                id: name, title: title, authors: [], year: year, type: "paper",
                venue: "", topics: [], tags: [], abstract: "",
                status: "unread", rating: 0, favorite: false, notes: "", pages: pdf.pageCount
            )
            data.docs[name] = doc
            data.order.insert(name, at: 0)
            addedNames.append(name)
            added += 1
        }
        if added > 0 {
            persist()
            toast("已导入 \(added) 篇文献", kind: .success)
            // AI 立即编目：体裁分类 / 研究主题 / 关键词 / 中文摘要
            Task { @MainActor in
                await AIService.analyzeBatch(ids: addedNames, store: self)
            }
        } else {
            toast("导入失败：无法读取 PDF", kind: .danger)
        }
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

    func toast(_ msg: String, kind: Toast.Kind = .info, undo: (() -> Void)? = nil) {
        let t = Toast(msg: msg, kind: kind, undo: undo)
        toasts.append(t)
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: undo == nil ? 3_200_000_000 : 6_000_000_000)
            self?.toasts.removeAll { $0.id == t.id }
        }
    }
}