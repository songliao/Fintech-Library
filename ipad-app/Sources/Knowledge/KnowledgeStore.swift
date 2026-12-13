import Foundation
import Observation

/// V3 知识层：主题、知识卡、关系（knowledge/*.json），矩阵与问答按需加载。
/// 和 LibraryStore 一样放在 iCloud 工作目录下；检索索引另放本机（SearchIndex）。
@MainActor
@Observable
final class KnowledgeStore {
    private(set) var topics: [Topic] = []
    private(set) var cards: [KnowledgeCard] = []
    private(set) var relations: [Relation] = []
    private(set) var matrices: [String: MatrixSheet] = [:]
    private(set) var sessions: [AskSession] = []

    @ObservationIgnored private var topicDeleted: [String: Double] = [:]
    @ObservationIgnored private var cardDeleted: [String: Double] = [:]
    @ObservationIgnored private var relationDeleted: [String: Double] = [:]
    @ObservationIgnored private var saveTasks: [String: Task<Void, Never>] = [:]
    /// 知识卡写盘后回调（LibraryStore 用来刷新检索索引）
    @ObservationIgnored var onCardsSaved: (() -> Void)?

    let io: KnowledgeFileIO
    /// iCloud 工作目录对应的本机镜像（没有用 iCloud 时为 nil）
    @ObservationIgnored private let mirror: KnowledgeFileIO?

    init(root: URL, mirrorRoot: URL? = nil) {
        io = KnowledgeFileIO(dir: root.appendingPathComponent("knowledge", isDirectory: true))
        mirror = mirrorRoot.map { KnowledgeFileIO(dir: $0.appendingPathComponent("knowledge", isDirectory: true)) }
        io.bootstrap()
        mirror?.bootstrap()
        let waiting = io.requestDownloads()
        if let mirror { io.sync(with: mirror) }
        reload()
        if waiting > 0 { waitForDownloads() }
    }

    /// 新设备首次启动时 knowledge/ 可能还是 iCloud 占位符：等落地后合并并重读
    private func waitForDownloads() {
        Task { @MainActor [weak self] in
            for _ in 0..<60 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self else { return }
                if self.io.requestDownloads() == 0 { break }
            }
            self?.refreshFromDisk()
        }
    }

    /// 回到前台或下载完成后：先写出未保存的改动，再读回磁盘（含另一台设备的更新）
    func refreshFromDisk() {
        flushAll()
        if let mirror { io.sync(with: mirror) }
        reload()
    }

    func reload() {
        let t = io.read(io.topicsURL, as: Topic.self)
        topics = t.items.sorted { $0.order < $1.order }
        topicDeleted = t.deleted
        let c = io.read(io.cardsURL, as: KnowledgeCard.self)
        cards = c.items
        cardDeleted = c.deleted
        let r = io.read(io.relationsURL, as: Relation.self)
        relations = r.items
        relationDeleted = r.deleted
        var sheets: [String: MatrixSheet] = [:]
        for id in io.listIDs(in: io.matrixDir) {
            if let m = io.read(io.matrixDir.appendingPathComponent(id + ".json"), as: MatrixSheet.self).items.first { sheets[m.topicId] = m }
        }
        if sheets != matrices { matrices = sheets }
        sessions = io.listIDs(in: io.askDir).compactMap { io.read(io.askURL($0), as: AskSession.self).items.first }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    // MARK: - 主题

    func topic(_ id: String?) -> Topic? {
        guard let id else { return nil }
        return topics.first { $0.id == id }
    }

    /// 迁移结果写回（只在有变化时调用）
    func replaceTopics(_ list: [Topic]) {
        topics = list.sorted { $0.order < $1.order }
        scheduleSave(.topics)
    }

    @discardableResult
    func createTopic(named raw: String) -> Topic {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = topics.first(where: { KnowledgeMigration.normalized($0.name) == KnowledgeMigration.normalized(name) }) {
            return existing
        }
        let now = nowStamp()
        let t = Topic(id: Topic.stableID(for: name), name: name,
                      colorIndex: topics.count % KnowledgeMigration.paletteCount,
                      order: (topics.map(\.order).max() ?? -1) + 1, createdAt: now, updatedAt: now)
        topicDeleted[t.id] = nil
        topics.append(t)
        scheduleSave(.topics)
        return t
    }

    // MARK: - 知识卡

    func cards(forDoc docId: String) -> [KnowledgeCard] {
        cards.filter { $0.source?.docId == docId || $0.docRefs.contains(docId) }
    }

    /// 每篇文献的知识卡数（一次遍历；列表与地图用，避免逐篇过滤全部卡片）
    var cardCounts: [String: Int] {
        var out: [String: Int] = [:]
        for c in cards {
            var ids = Set(c.docRefs)
            if let d = c.source?.docId { ids.insert(d) }
            for id in ids { out[id, default: 0] += 1 }
        }
        return out
    }

    func cards(forTopic topicId: String) -> [KnowledgeCard] {
        cards.filter { $0.topicId == topicId }
    }

    func upsertCard(_ card: KnowledgeCard) {
        var card = card
        card.updatedAt = nowStamp()
        if let i = cards.firstIndex(where: { $0.id == card.id }) {
            cards[i] = card
        } else {
            cardDeleted[card.id] = nil
            cards.append(card)
        }
        scheduleSave(.cards)
    }

    func deleteCard(_ id: String) {
        cards.removeAll { $0.id == id }
        cardDeleted[id] = nowStamp()
        scheduleSave(.cards)
    }

    // MARK: - 关系

    func cites(_ docId: String) -> [String] {
        relations.filter { $0.from == docId && $0.kind == .cites }.map(\.to)
    }

    func citedBy(_ docId: String) -> [String] {
        relations.filter { $0.to == docId && $0.kind == .cites }.map(\.from)
    }

    /// 用一篇文献新解析出的引用整体替换它原有的出边
    func setCitations(from docId: String, to targets: [(id: String, confidence: Int?, evidence: String?)]) {
        let now = nowStamp()
        for r in relations where r.from == docId { relationDeleted[r.id] = now }
        relations.removeAll { $0.from == docId }
        for t in targets where t.id != docId {
            let r = Relation(from: docId, to: t.id, kind: .cites, confidence: t.confidence, evidence: t.evidence, updatedAt: now)
            relationDeleted[r.id] = nil
            relations.append(r)
        }
        scheduleSave(.relations)
    }

    // MARK: - 矩阵（T-D6）

    func matrix(for topicId: String) -> MatrixSheet {
        // 启动时已全部读入；视图 body 里会调用，不能在这里改状态
        matrices[topicId] ?? MatrixSheet(topicId: topicId, dimensions: [], cells: [], synthesis: nil, oneLiners: nil, updatedAt: 0)
    }

    func saveMatrix(_ sheet: MatrixSheet) {
        var sheet = sheet
        sheet.updatedAt = nowStamp()
        matrices[sheet.topicId] = sheet
        write([sheet], to: io.matrixURL(sheet.topicId))
    }

    // MARK: - 问答（T-D7）

    func saveSession(_ session: AskSession) {
        var session = session
        session.updatedAt = nowStamp()
        sessions.removeAll { $0.id == session.id }
        sessions.insert(session, at: 0)
        write([session], to: io.askURL(session.id))
    }

    // MARK: - G-33 删除文献的连带处理

    struct DocRemoval {
        var docIds: [String]
        var cards: [KnowledgeCard]
        var relations: [Relation]
        var matrices: [MatrixSheet]
    }

    /// 知识卡保留并标注「原文已删除」，关系与矩阵行移除；返回快照用于撤销
    func handleDocsDeleted(_ ids: [String]) -> DocRemoval {
        let set = Set(ids)
        let touchedCards = cards.filter { c in c.source.map { set.contains($0.docId) } ?? false }
        let touchedRelations = relations.filter { set.contains($0.from) || set.contains($0.to) }
        let now = nowStamp()
        for i in cards.indices where cards[i].source.map({ set.contains($0.docId) }) ?? false {
            cards[i].sourceDeleted = true
            cards[i].updatedAt = now
        }
        for r in touchedRelations { relationDeleted[r.id] = now }
        relations.removeAll { set.contains($0.from) || set.contains($0.to) }
        var touchedMatrices: [MatrixSheet] = []
        for topicId in matrices.keys.sorted() {
            var m = matrix(for: topicId)
            guard m.cells.contains(where: { set.contains($0.docId) }) else { continue }
            touchedMatrices.append(m)
            m.cells.removeAll { set.contains($0.docId) }
            saveMatrix(m)
        }
        if !touchedCards.isEmpty { scheduleSave(.cards) }
        if !touchedRelations.isEmpty { scheduleSave(.relations) }
        return DocRemoval(docIds: ids, cards: touchedCards, relations: touchedRelations, matrices: touchedMatrices)
    }

    func undoDocRemoval(_ snap: DocRemoval) {
        let now = nowStamp()
        for c in snap.cards {
            var c = c
            c.updatedAt = now
            if let i = cards.firstIndex(where: { $0.id == c.id }) { cards[i] = c } else { cards.append(c) }
        }
        for r in snap.relations where !relations.contains(where: { $0.id == r.id }) {
            var r = r
            r.updatedAt = now
            relationDeleted[r.id] = nil
            relations.append(r)
        }
        for m in snap.matrices { saveMatrix(m) }
        scheduleSave(.cards)
        scheduleSave(.relations)
    }

    // MARK: - 保存（防抖 + 写前合并）

    enum FileKind: String { case topics, cards, relations }

    @ObservationIgnored private var dirty: Set<FileKind> = []

    func scheduleSave(_ kind: FileKind) {
        dirty.insert(kind)
        saveTasks[kind.rawValue]?.cancel()
        saveTasks[kind.rawValue] = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard let self, !Task.isCancelled else { return }
            self.flush(kind)
        }
    }

    func flushAll() {
        for k in [FileKind.topics, .cards, .relations] where dirty.contains(k) { flush(k) }
    }

    /// 云端文件尚未下载时稍后重试，内容先留在内存
    private func write<T: KnowledgeRecord>(_ items: [T], to url: URL, attempt: Int = 0) {
        do {
            try io.mergeAndWrite(KnowledgeEnvelope(items: items), to: url)
        } catch KnowledgeFileIO.Failure.notDownloaded where attempt < 60 {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                self?.write(items, to: url, attempt: attempt + 1)
            }
        } catch {}
    }

    private func retryIfWaiting(_ kind: FileKind, _ url: URL) {
        guard KnowledgeFileIO.isPlaceholder(url) else { return }
        saveTasks[kind.rawValue] = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            self?.flush(kind)
        }
    }

    private func flush(_ kind: FileKind) {
        switch kind {
        case .topics:
            if let env = try? io.mergeAndWrite(KnowledgeEnvelope(items: topics, deleted: topicDeleted), to: io.topicsURL) {
                dirty.remove(.topics)
                topics = env.items.sorted { $0.order < $1.order }
                topicDeleted = env.deleted
            } else { retryIfWaiting(kind, io.topicsURL) }
        case .cards:
            if let env = try? io.mergeAndWrite(KnowledgeEnvelope(items: cards, deleted: cardDeleted), to: io.cardsURL) {
                dirty.remove(.cards)
                cards = env.items
                cardDeleted = env.deleted
            } else { retryIfWaiting(kind, io.cardsURL) }
            onCardsSaved?()
        case .relations:
            if let env = try? io.mergeAndWrite(KnowledgeEnvelope(items: relations, deleted: relationDeleted), to: io.relationsURL) {
                dirty.remove(.relations)
                relations = env.items
                relationDeleted = env.deleted
            } else { retryIfWaiting(kind, io.relationsURL) }
        }
    }
}
