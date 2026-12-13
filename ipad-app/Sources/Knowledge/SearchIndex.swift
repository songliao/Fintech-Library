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
        var rowid: Int64 = 0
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

    /// 最新一次重建请求的编号。旧请求在下一个检查点自动放弃
    private let genLock = NSLock()
    private func nextGeneration() -> Int { genLock.lock(); defer { genLock.unlock() }; rebuildGeneration += 1; return rebuildGeneration }
    private func isCurrent(_ g: Int) -> Bool { genLock.lock(); defer { genLock.unlock() }; return g == rebuildGeneration }

    @MainActor
    func scheduleRebuild(store: LibraryStore) {
        let docs = store.data.order.compactMap { store.data.docs[$0] }.map { d in
            let meta = [d.title, d.authors.joined(separator: " "), d.venue, d.tldr ?? "", d.abstract, d.abstractZh ?? "",
                        d.tags.joined(separator: " "), d.topics.joined(separator: " ")].filter { !$0.isEmpty }.joined(separator: "\n")
            return DocSnapshot(
                id: d.id,
                // 只看影响检索的内容：阅读进度、打开时间等变化不重建（重建要重读整本 PDF 并重算向量）
                signature: "\(store.fileSize(d.id))|\(AtlasLayout.stableHash(meta))",
                meta: meta,
                pdf: FileManager.default.fileExists(atPath: store.pdfURL(d.id).path) ? store.pdfURL(d.id) : nil
            )
        }
        let cards = store.knowledge.cards.map { c in
            CardSnapshot(id: c.id, docId: c.source?.docId ?? "", page: c.source?.page,
                         text: [c.text, c.source?.quote ?? "", c.aiGloss ?? ""].filter { !$0.isEmpty }.joined(separator: "\n"))
        }
        isRebuilding = true
        let gen = nextGeneration()
        queue.async { [weak self] in
            guard let self, self.db != nil, self.isCurrent(gen) else { return }
            let stale = self.prepareRebuild(docs: docs, cards: cards)
            self.indexStep(stale[...], gen: gen)
        }
    }

    /// 一次只处理一篇，然后把自己重新排到队尾：期间用户的搜索与提问可以插队
    private func indexStep(_ docs: ArraySlice<DocSnapshot>, gen: Int) {
        guard isCurrent(gen) else { return }
        guard let doc = docs.first else {
            Task { @MainActor in if self.isCurrent(gen) { self.isRebuilding = false } }
            embedStep(after: 0, gen: gen)
            return
        }
        indexDoc(doc)
        queue.async { [weak self] in self?.indexStep(docs.dropFirst(), gen: gen) }
    }

    private func embedStep(after rowid: Int64, gen: Int) {
        guard isCurrent(gen), let last = embedBatch(after: rowid, limit: 24) else { return }
        queue.async { [weak self] in self?.embedStep(after: last, gen: gen) }
    }

    /// 同步完成全部步骤，供单元测试调用
    func rebuildNow(docs: [DocSnapshot], cards: [CardSnapshot]) {
        _ = nextGeneration()
        queue.sync {
            guard db != nil else { return }
            for d in prepareRebuild(docs: docs, cards: cards) { indexDoc(d) }
            var last: Int64 = 0
            while let next = embedBatch(after: last, limit: 24) { last = next }
        }
    }

    /// 去掉已删除的文献、增量同步知识卡；返回需要（重新）索引的文献
    private func prepareRebuild(docs: [DocSnapshot], cards: [CardSnapshot]) -> [DocSnapshot] {
        var indexed: [String: String] = [:]
        query("SELECT doc_id, signature FROM indexed_docs") { stmt in
            indexed[Self.col(stmt, 0)] = Self.col(stmt, 1)
        }
        let live = Set(docs.map(\.id))
        _ = exec("BEGIN")
        for (id, _) in indexed where !live.contains(id) { removeDoc(id) }
        // 没变的卡片保留原行，已算好的向量不丢
        var keep = Set<String>()
        var drop: [Int64] = []
        let wanted = Dictionary(cards.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        query("SELECT rowid, ref, doc_id, page, text FROM chunks WHERE kind='card'") { stmt in
            let ref = Self.col(stmt, 1)
            if let c = wanted[ref], !keep.contains(ref), c.docId == Self.col(stmt, 2), (c.page.map(String.init) ?? "") == Self.col(stmt, 3),
               c.text.trimmingCharacters(in: .whitespacesAndNewlines) == Self.col(stmt, 4) {
                keep.insert(ref)
            } else {
                drop.append(sqlite3_column_int64(stmt, 0))
            }
        }
        for r in drop {
            run("DELETE FROM vectors WHERE chunk_rowid=?", [String(r)])
            run("DELETE FROM chunks WHERE rowid=?", [String(r)])
        }
        for c in cards where !keep.contains(c.id) {
            insertChunk(kind: .card, docId: c.docId, ref: c.id, page: c.page, text: c.text)
        }
        _ = exec("COMMIT")
        return docs.filter { indexed[$0.id] != $0.signature }
    }

    private func indexDoc(_ doc: DocSnapshot) {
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

    /// T-D5：给还没有向量的段落 / 知识卡补算本机嵌入。返回本批最后一个 rowid；没有可做的或模型不可用时返回 nil
    private func embedBatch(after rowid: Int64, limit: Int) -> Int64? {
        var todo: [(Int64, String)] = []
        query("SELECT rowid, text FROM chunks WHERE kind != 'doc' AND rowid > CAST(? AS INTEGER) AND rowid NOT IN (SELECT chunk_rowid FROM vectors) ORDER BY rowid LIMIT \(limit)", [String(rowid)]) { stmt in
            todo.append((sqlite3_column_int64(stmt, 0), Self.col(stmt, 1)))
        }
        guard let last = todo.last?.0 else { return nil }
        // 两个模型都不可用（未下载 / 模拟器）：这次不做，下次重建再补
        guard Embedder.Model.allCases.contains(where: Embedder.shared.isAvailable) else { return nil }
        _ = exec("BEGIN")
        for (rowid, text) in todo {
            guard let (model, v) = Embedder.shared.vector(text) else { continue }
            guard let stmt = prepare("INSERT OR REPLACE INTO vectors(chunk_rowid, model, dim, data) VALUES(?, ?, ?, ?)", []) else { continue }
            sqlite3_bind_int64(stmt, 1, rowid)
            sqlite3_bind_text(stmt, 2, model.rawValue, -1, Self.transient)
            sqlite3_bind_int(stmt, 3, Int32(v.count))
            let blob = Embedder.encode(v)
            _ = blob.withUnsafeBytes { sqlite3_bind_blob(stmt, 4, $0.baseAddress, Int32(blob.count), Self.transient) }
            sqlite3_step(stmt)
            sqlite3_finalize(stmt)
        }
        _ = exec("COMMIT")
        return last
    }

    // MARK: - 混合召回（T-A6 用：FTS5 + 向量，RRF 融合）

    /// 拆出全文检索词。trigram 只能匹配 ≥3 个字符：外文按词，中文连续片段按 3 字滑窗（整句很少逐字出现）
    static func searchTerms(_ q: String) -> [String] {
        var out: [String] = []
        func flush(_ run: String, han: Bool) {
            guard run.count >= 3 else { return }
            if !han || run.count == 3 { out.append(run); return }
            let chars = Array(run)
            for i in 0...(chars.count - 3) { out.append(String(chars[i..<(i + 3)])) }
        }
        var run = "", runHan = false
        for ch in q {
            let han = ch.unicodeScalars.contains { $0.properties.isIdeographic }
            let word = han || ch.isLetter || ch.isNumber || ch == "-"
            if !word || (han != runHan && !run.isEmpty) { flush(run, han: runHan); run = "" }
            if word { run.append(ch); runHan = han }
        }
        flush(run, han: runHan)
        var seen = Set<String>()
        return out.filter { seen.insert($0.lowercased()).inserted }.prefix(60).map { $0 }
    }

    /// 在给定文献范围内取最相关的原文段落（pagesOnly = false 时也含知识卡）。
    /// extra：补充检索词（如中文提问对应的英文术语），只参与全文检索
    func hybridSync(_ raw: String, docIds: Set<String>?, limit: Int = 8, extra: [String] = [], pagesOnly: Bool = false) -> [Hit] {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, db != nil else { return [] }
        if let docIds, docIds.isEmpty { return [] }
        var byRow: [Int64: Hit] = [:]
        // 范围过滤必须在 SQL 里做：先取前 N 条再过滤，会让单篇范围在大书库里查不到任何内容
        let ids = docIds.map(Array.init) ?? []
        let scope = (docIds == nil ? "" : " AND doc_id IN (\(ids.map { _ in "?" }.joined(separator: ",")))") + (pagesOnly ? " AND kind = 'page'" : " AND kind != 'doc'")
        func hit(_ stmt: OpaquePointer) -> Hit {
            Hit(kind: Hit.Kind(rawValue: Self.col(stmt, 0)) ?? .page, docId: Self.col(stmt, 1), ref: Self.col(stmt, 2),
                page: Int(Self.col(stmt, 3)), text: Self.col(stmt, 4), rowid: sqlite3_column_int64(stmt, 5))
        }
        // 1) 全文：拆词 OR
        var fts: [Int64] = []
        let terms = Self.searchTerms(q) + extra.filter { $0.count >= 3 }
        let match = terms.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }.joined(separator: " OR ")
        if !match.isEmpty {
            query("SELECT kind, doc_id, ref, page, text, rowid FROM chunks WHERE chunks MATCH ?\(scope) ORDER BY bm25(chunks) LIMIT 60", [match] + ids) { stmt in
                let h = hit(stmt)
                byRow[h.rowid] = h
                fts.append(h.rowid)
            }
        }
        // 2) 向量：查询分别用两种模型编码，只与同模型向量比较
        var vec: [(Int64, Float)] = []
        for m in Embedder.Model.allCases {
            guard let (_, qv) = Embedder.shared.vector(q, model: m) else { continue }
            query("SELECT chunk_rowid, data FROM vectors WHERE model = ? AND chunk_rowid IN (SELECT rowid FROM chunks WHERE 1=1\(scope))", [m.rawValue] + ids) { stmt in
                guard let bytes = sqlite3_column_blob(stmt, 1) else { return }
                let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(stmt, 1)))
                vec.append((sqlite3_column_int64(stmt, 0), Embedder.cosine(qv, Embedder.decode(data))))
            }
        }
        let vecTop = vec.sorted { $0.1 > $1.1 }.prefix(60).map(\.0)
        let fused = Array(Embedder.fuse([fts, Array(vecTop)]).prefix(limit))
        let missing = fused.filter { byRow[$0] == nil }
        if !missing.isEmpty {
            let ids = missing.map(String.init).joined(separator: ",")
            query("SELECT kind, doc_id, ref, page, text, rowid FROM chunks WHERE rowid IN (\(ids))") { stmt in
                let h = hit(stmt)
                byRow[h.rowid] = h
            }
        }
        return fused.compactMap { byRow[$0] }
    }

    func hybrid(_ q: String, docIds: Set<String>?, limit: Int = 8, extra: [String] = [], pagesOnly: Bool = false) async -> [Hit] {
        await withCheckedContinuation { cont in
            queue.async { cont.resume(returning: self.hybridSync(q, docIds: docIds, limit: limit, extra: extra, pagesOnly: pagesOnly)) }
        }
    }

    func vectorCount() -> Int {
        queue.sync { Int(scalar("SELECT count(*) FROM vectors") ?? "0") ?? 0 }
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
