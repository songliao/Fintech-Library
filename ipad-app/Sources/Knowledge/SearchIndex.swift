import Foundation
import PDFKit
import SQLite3

/// T-D5：本机检索索引（SQLite FTS5，trigram 分词以支持中文子串）。
/// 只放 Application Support，不进 iCloud、不进备份；删除后下次启动按文献签名自动重建。
/// 段落向量表已建好，由 M3/M4 的本机嵌入（决策 D-2）填充。
final class SearchIndex: @unchecked Sendable {
    struct Hit: Hashable, Identifiable {
        enum Kind: String { case doc, page, card }
        var kind: Kind
        var docId: String
        var ref: String
        var page: Int?
        var text: String
        var id: String { "\(kind.rawValue)|\(docId)|\(ref)|\(page ?? 0)|\(text.hashValue)" }
    }

    struct Results: Equatable {
        var query = ""
        var docs: [String] = []
        var cards: [Hit] = []
        var passages: [Hit] = []
        var isEmpty: Bool { docs.isEmpty && cards.isEmpty && passages.isEmpty }
    }

    /// 重建时从主线程拍下的快照（值类型，可跨线程）
    struct DocSnapshot: Sendable {
        var id: String
        var signature: String
        var meta: String
        var pdf: URL?
    }

    struct CardSnapshot: Sendable {
        var id: String
        var docId: String
        var page: Int?
        var text: String
    }

    static var defaultURL: URL {
        let fm = FileManager.default
        var dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SearchIndex", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        return dir.appendingPathComponent("index.sqlite")
    }

    static let schemaVersion = "1"
    let url: URL
    private let queue = DispatchQueue(label: "fintechlibrary.search-index", qos: .utility)
    private var db: OpaquePointer?
    private var rebuildGeneration = 0
    /// 索引进度（主线程读取，用于设置页「本机检索索引」）
    @MainActor private(set) var isRebuilding = false

    init(url: URL) {
        self.url = url
        queue.sync { self.open() }
    }

    deinit {
        if let db { sqlite3_close(db) }
    }

    // MARK: - 打开与建表

    private func open() {
        if sqlite3_open(url.path, &db) != SQLITE_OK || !createSchema() {
            // 文件损坏：删掉重建，索引本来就能从原始数据恢复
            if let db { sqlite3_close(db) }
            db = nil
            try? FileManager.default.removeItem(at: url)
            guard sqlite3_open(url.path, &db) == SQLITE_OK else { db = nil; return }
            _ = createSchema()
        }
    }

    private func createSchema() -> Bool {
        let sql = """
        PRAGMA journal_mode=WAL;
        CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value TEXT);
        CREATE TABLE IF NOT EXISTS indexed_docs(doc_id TEXT PRIMARY KEY, signature TEXT NOT NULL);
        CREATE VIRTUAL TABLE IF NOT EXISTS chunks USING fts5(kind UNINDEXED, doc_id UNINDEXED, ref UNINDEXED, page UNINDEXED, text, tokenize='trigram');
        CREATE TABLE IF NOT EXISTS vectors(chunk_rowid INTEGER PRIMARY KEY, model TEXT NOT NULL, dim INTEGER NOT NULL, data BLOB NOT NULL);
        """
        guard exec(sql) else { return false }
        if scalar("SELECT value FROM meta WHERE key='schema'") != Self.schemaVersion {
            _ = exec("DELETE FROM chunks; DELETE FROM indexed_docs; DELETE FROM vectors;")
            _ = exec("INSERT OR REPLACE INTO meta(key, value) VALUES('schema', '\(Self.schemaVersion)')")
        }
        return true
    }

    // MARK: - 重建

    @MainActor
    func scheduleRebuild(store: LibraryStore) {
        let docs = store.data.order.compactMap { store.data.docs[$0] }.map { d in
            DocSnapshot(
                id: d.id,
                signature: "\(d.modifiedAt ?? 0)|\(store.fileSize(d.id))",
                meta: [d.title, d.authors.joined(separator: " "), d.venue, d.tldr ?? "", d.abstract, d.abstractZh ?? "",
                       d.tags.joined(separator: " "), d.topics.joined(separator: " ")].filter { !$0.isEmpty }.joined(separator: "\n"),
                pdf: FileManager.default.fileExists(atPath: store.pdfURL(d.id).path) ? store.pdfURL(d.id) : nil
            )
        }
        let cards = store.knowledge.cards.map { c in
            CardSnapshot(id: c.id, docId: c.source?.docId ?? "", page: c.source?.page,
                         text: [c.text, c.source?.quote ?? "", c.aiGloss ?? ""].filter { !$0.isEmpty }.joined(separator: "\n"))
        }
        isRebuilding = true
        queue.async { [weak self] in
            guard let self else { return }
            self.rebuildGeneration += 1
            self.applyRebuild(docs: docs, cards: cards, generation: self.rebuildGeneration)
            Task { @MainActor in self.isRebuilding = false }
        }
    }

    /// 只在队列上调用；也供单元测试同步调用
    func rebuildNow(docs: [DocSnapshot], cards: [CardSnapshot]) {
        queue.sync {
            rebuildGeneration += 1
            applyRebuild(docs: docs, cards: cards, generation: rebuildGeneration)
        }
    }

    private func applyRebuild(docs: [DocSnapshot], cards: [CardSnapshot], generation: Int) {
        guard db != nil else { return }
        var indexed: [String: String] = [:]
        query("SELECT doc_id, signature FROM indexed_docs") { stmt in
            indexed[Self.col(stmt, 0)] = Self.col(stmt, 1)
        }
        let live = Set(docs.map(\.id))
        _ = exec("BEGIN")
        for (id, _) in indexed where !live.contains(id) {
            removeDoc(id)
        }
        _ = exec("COMMIT")
        for doc in docs where indexed[doc.id] != doc.signature {
            // 有新的重建请求时放弃本轮，避免重复劳动
            if generation != rebuildGeneration { return }
            let pages = doc.pdf.map(Self.pageTexts) ?? []
            _ = exec("BEGIN")
            removeDoc(doc.id)
            insertChunk(kind: .doc, docId: doc.id, ref: "meta", page: nil, text: doc.meta)
            for (i, text) in pages.enumerated() {
                for (j, para) in Self.chunk(text).enumerated() {
                    insertChunk(kind: .page, docId: doc.id, ref: "p\(i + 1).\(j)", page: i + 1, text: para)
                }
            }
            run("INSERT OR REPLACE INTO indexed_docs(doc_id, signature) VALUES(?, ?)", [doc.id, doc.signature])
            _ = exec("COMMIT")
        }
        _ = exec("BEGIN")
        _ = exec("DELETE FROM chunks WHERE kind='card'")
        for c in cards {
            insertChunk(kind: .card, docId: c.docId, ref: c.id, page: c.page, text: c.text)
        }
        _ = exec("COMMIT")
    }

    private func removeDoc(_ id: String) {
        run("DELETE FROM vectors WHERE chunk_rowid IN (SELECT rowid FROM chunks WHERE doc_id=? AND kind!='card')", [id])
        run("DELETE FROM chunks WHERE doc_id=? AND kind!='card'", [id])
        run("DELETE FROM indexed_docs WHERE doc_id=?", [id])
    }

    private func insertChunk(kind: Hit.Kind, docId: String, ref: String, page: Int?, text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        run("INSERT INTO chunks(kind, doc_id, ref, page, text) VALUES(?, ?, ?, ?, ?)",
            [kind.rawValue, docId, ref, page.map(String.init) ?? "", t])
    }

    static func pageTexts(_ url: URL) -> [String] {
        guard let pdf = PDFDocument(url: url) else { return [] }
        return (0..<pdf.pageCount).map { pdf.page(at: $0)?.string ?? "" }
    }

    /// 按空行切段，过长的段按 ~600 字再切，过短的合并
    static func chunk(_ text: String, limit: Int = 600) -> [String] {
        let paras = text.replacingOccurrences(of: "\r", with: "")
            .components(separatedBy: "\n\n")
            .map { $0.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        var out: [String] = []
        var buf = ""
        for p in paras {
            if buf.count + p.count + 1 <= limit {
                buf += buf.isEmpty ? p : " " + p
            } else {
                if !buf.isEmpty { out.append(buf) }
                var rest = Substring(p)
                while rest.count > limit {
                    out.append(String(rest.prefix(limit)))
                    rest = rest.dropFirst(limit)
                }
                buf = String(rest)
            }
        }
        if !buf.isEmpty { out.append(buf) }
        return out
    }

    // MARK: - 查询（G-07：文献 / 知识卡 / 原文段落三组）

    func search(_ raw: String, limit: Int = 30) async -> Results {
        await withCheckedContinuation { cont in
            queue.async { cont.resume(returning: self.searchSync(raw, limit: limit)) }
        }
    }

    func searchSync(_ raw: String, limit: Int = 30) -> Results {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var results = Results(query: q)
        guard !q.isEmpty, db != nil else { return results }
        var hits: [Hit] = []
        let collect: (OpaquePointer) -> Void = { stmt in
            hits.append(Hit(kind: Hit.Kind(rawValue: Self.col(stmt, 0)) ?? .page, docId: Self.col(stmt, 1),
                            ref: Self.col(stmt, 2), page: Int(Self.col(stmt, 3)), text: Self.col(stmt, 4)))
        }
        if q.count >= 3 {
            // trigram 只能匹配 ≥3 个字符；整个查询作为短语
            let phrase = "\"" + q.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            query("SELECT kind, doc_id, ref, page, text FROM chunks WHERE chunks MATCH ? ORDER BY bm25(chunks) LIMIT \(limit * 3)",
                  [phrase], collect)
        } else {
            let like = "%" + q.replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "_", with: "\\_") + "%"
            query("SELECT kind, doc_id, ref, page, text FROM chunks WHERE text LIKE ? ESCAPE '\\' LIMIT \(limit * 3)",
                  [like], collect)
        }
        var seenDocs = Set<String>()
        for h in hits {
            switch h.kind {
            case .doc:
                if seenDocs.insert(h.docId).inserted { results.docs.append(h.docId) }
            case .card:
                if results.cards.count < limit { results.cards.append(h) }
            case .page:
                if results.passages.count < limit {
                    var p = h
                    p.text = Self.snippet(h.text, around: q)
                    results.passages.append(p)
                }
            }
        }
        return results
    }

    static func snippet(_ text: String, around q: String, radius: Int = 60) -> String {
        guard let r = text.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) else {
            return String(text.prefix(radius * 2))
        }
        let start = text.index(r.lowerBound, offsetBy: -radius, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(r.upperBound, offsetBy: radius, limitedBy: text.endIndex) ?? text.endIndex
        return (start > text.startIndex ? "…" : "") + text[start..<end] + (end < text.endIndex ? "…" : "")
    }

    // MARK: - 统计（设置页）

    func stats() -> (chunks: Int, bytes: Int64) {
        let n = queue.sync { Int(scalar("SELECT count(*) FROM chunks") ?? "0") ?? 0 }
        let size = ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? NSNumber)?.int64Value ?? 0
        return (n, size)
    }

    /// 测试 / 设置页「重建」：清空后由下一次 scheduleRebuild 全量重建
    func reset() {
        queue.sync { _ = exec("DELETE FROM chunks; DELETE FROM indexed_docs; DELETE FROM vectors;") }
    }

    // MARK: - SQLite 小工具

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private static func col(_ stmt: OpaquePointer, _ i: Int32) -> String {
        guard let c = sqlite3_column_text(stmt, i) else { return "" }
        return String(cString: c)
    }

    @discardableResult
    private func exec(_ sql: String) -> Bool {
        sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
    }

    private func scalar(_ sql: String) -> String? {
        var out: String?
        query(sql) { out = Self.col($0, 0) }
        return out
    }

    private func prepare(_ sql: String, _ args: [String]) -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        for (i, a) in args.enumerated() {
            sqlite3_bind_text(stmt, Int32(i + 1), a, -1, Self.transient)
        }
        return stmt
    }

    private func run(_ sql: String, _ args: [String]) {
        guard let stmt = prepare(sql, args) else { return }
        sqlite3_step(stmt)
        sqlite3_finalize(stmt)
    }

    private func query(_ sql: String, _ args: [String] = [], _ row: (OpaquePointer) -> Void) {
        guard let stmt = prepare(sql, args) else { return }
        while sqlite3_step(stmt) == SQLITE_ROW { row(stmt) }
        sqlite3_finalize(stmt)
    }
}
