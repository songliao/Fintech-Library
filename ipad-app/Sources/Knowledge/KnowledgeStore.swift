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

    init(root: URL) {
        io = KnowledgeFileIO(dir: root.appendingPathComponent("knowledge", isDirectory: true))
        io.bootstrap()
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

    func renameTopic(_ id: String, to name: String) {
        guard let i = topics.firstIndex(where: { $0.id == id }) else { return }
        topics[i].name = name
        topics[i].updatedAt = nowStamp()
        scheduleSave(.topics)
    }

    // MARK: - 知识卡

    func cards(forDoc docId: String) -> [KnowledgeCard] {
        cards.filter { $0.source?.docId == docId || $0.docRefs.contains(docId) }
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
        if let m = matrices[topicId] { return m }
        let m = io.read(io.matrixURL(topicId), as: MatrixSheet.self).items.first
            ?? MatrixSheet(topicId: topicId, dimensions: [], cells: [], synthesis: nil, oneLiners: nil, updatedAt: 0)
        matrices[topicId] = m
        return m
    }

    func saveMatrix(_ sheet: MatrixSheet) {
        var sheet = sheet
        sheet.updatedAt = nowStamp()
        matrices[sheet.topicId] = sheet
        let io = io
        try? io.mergeAndWrite(KnowledgeEnvelope(items: [sheet]), to: io.matrixURL(sheet.topicId))
    }

    // MARK: - 问答（T-D7）

    func saveSession(_ session: AskSession) {
        var session = session
        session.updatedAt = nowStamp()
        sessions.removeAll { $0.id == session.id }
        sessions.insert(session, at: 0)
        try? io.mergeAndWrite(KnowledgeEnvelope(items: [session]), to: io.askURL(session.id))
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
        for topicId in io.listIDs(in: io.matrixDir) {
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

    func scheduleSave(_ kind: FileKind) {
        saveTasks[kind.rawValue]?.cancel()
        saveTasks[kind.rawValue] = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard let self, !Task.isCancelled else { return }
            self.flush(kind)
        }
    }

    func flushAll() {
        for k in [FileKind.topics, .cards, .relations] { flush(k) }
    }

    private func flush(_ kind: FileKind) {
        switch kind {
        case .topics:
            if let env = try? io.mergeAndWrite(KnowledgeEnvelope(items: topics, deleted: topicDeleted), to: io.topicsURL) {
                topics = env.items.sorted { $0.order < $1.order }
                topicDeleted = env.deleted
            }
        case .cards:
            if let env = try? io.mergeAndWrite(KnowledgeEnvelope(items: cards, deleted: cardDeleted), to: io.cardsURL) {
                cards = env.items
                cardDeleted = env.deleted
            }
            onCardsSaved?()
        case .relations:
            if let env = try? io.mergeAndWrite(KnowledgeEnvelope(items: relations, deleted: relationDeleted), to: io.relationsURL) {
                relations = env.items
                relationDeleted = env.deleted
            }
        }
    }
}
