import XCTest
@testable import FintechLibrary

/// 合并前审计中修复的问题，每条一个回归用例
@MainActor
final class KnowledgeSafetyTests: XCTestCase {
    private var root: URL!

    override func setUp() {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("audit-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    private func conflicts(_ io: KnowledgeFileIO) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: io.conflictsDir.path)) ?? []
    }

    /// 单台设备反复编辑不产生冲突副本
    func testOrdinaryEditsDoNotCreateConflictCopies() {
        let k = KnowledgeStore(root: root)
        var c = KnowledgeCard(kind: .concept, topicId: "t", text: "v0")
        for i in 1...5 {
            c.text = "v\(i)"
            k.upsertCard(c)
            k.flushAll()
            k.saveMatrix(MatrixSheet(topicId: "t", dimensions: [], cells: [], synthesis: "\(i)", oneLiners: nil, updatedAt: 0))
        }
        XCTAssertEqual(conflicts(k.io), [])
        // 重启后第一次编辑也一样
        let again = KnowledgeStore(root: root)
        c.text = "after relaunch"
        again.upsertCard(c)
        again.flushAll()
        XCTAssertEqual(conflicts(again.io), [])
        XCTAssertEqual(KnowledgeStore(root: root).cards.first?.text, "after relaunch")
    }

    /// 另一台设备的修改被覆盖时仍保留副本
    func testRealConflictKeepsLoser() throws {
        let k = KnowledgeStore(root: root)
        var c = KnowledgeCard(kind: .concept, topicId: nil, text: "mine")
        k.upsertCard(c)
        k.flushAll()
        c.text = "other device"
        c.updatedAt = nowStamp() + 1
        try k.io.write(KnowledgeEnvelope(items: [c]), to: k.io.cardsURL)
        Thread.sleep(forTimeInterval: 0.01)
        var mine = k.cards[0]
        mine.text = "mine again"
        k.upsertCard(mine)
        k.flushAll()
        XCTAssertEqual(conflicts(k.io).count, 1)
    }

    /// 一条坏数据不影响其余条目，且覆盖前备份原文件
    func testUnreadableItemIsSkippedAndBackedUp() throws {
        let good = KnowledgeCard(id: "good", kind: .concept, topicId: nil, text: "ok")
        let io = KnowledgeFileIO(dir: root.appendingPathComponent("knowledge"))
        io.bootstrap()
        var obj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(KnowledgeEnvelope(items: [good]))) as! [String: Any]
        var items = obj["items"] as! [[String: Any]]
        var future = items[0]
        future["id"] = "future"
        future["kind"] = "hologram"
        items.append(future)
        obj["items"] = items
        try JSONSerialization.data(withJSONObject: obj).write(to: io.cardsURL)

        let k = KnowledgeStore(root: root)
        XCTAssertEqual(k.cards.map(\.id), ["good"])
        k.upsertCard(KnowledgeCard(kind: .question, topicId: nil, text: "new"))
        k.flushAll()
        XCTAssertEqual(KnowledgeStore(root: root).cards.count, 2)
        XCTAssertTrue(conflicts(k.io).contains { $0.hasPrefix("cards-unreadable-") })
    }

    /// iCloud 打开前在本机积累的知识层，打开后要能看到；反向同样成立
    func testMirrorMergesBothWays() {
        let local = root.appendingPathComponent("local"), cloud = root.appendingPathComponent("cloud")
        let a = KnowledgeStore(root: local)
        a.upsertCard(KnowledgeCard(id: "l", kind: .concept, topicId: nil, text: "local card"))
        a.createTopic(named: "本机主题")
        a.flushAll()
        a.saveSession(AskSession(id: "s", title: "t", scope: AskScope(type: .all, ids: []), messages: [], createdAt: 0, updatedAt: 0))
        let b = KnowledgeStore(root: cloud)
        b.upsertCard(KnowledgeCard(id: "c", kind: .concept, topicId: nil, text: "cloud card"))
        b.flushAll()
        let merged = KnowledgeStore(root: cloud, mirrorRoot: local)
        XCTAssertEqual(Set(merged.cards.map(\.id)), ["l", "c"])
        XCTAssertEqual(merged.topics.map(\.name), ["本机主题"])
        XCTAssertEqual(merged.sessions.map(\.id), ["s"])
        XCTAssertEqual(Set(KnowledgeStore(root: local).cards.map(\.id)), ["l", "c"])
        XCTAssertEqual(conflicts(merged.io), [])
    }

    /// topics.json 晚到时，以真正的主题实体（颜色、顺序）为准
    func testPlaceholderTopicLosesToRealEntity() {
        var data = LibraryData(schemaVersion: KnowledgeMigration.currentSchema, order: ["a"], docs: [:])
        var d = Doc(id: "a", title: "A", authors: [], year: nil, type: "paper", venue: "", topics: ["X"], tags: [], abstract: "",
                    status: "unread", rating: 0, favorite: false, notes: "", pages: 1)
        d.topicIds = [Topic.stableID(for: "X")]
        data.docs["a"] = d
        let guessed = KnowledgeMigration.migrate(data, existing: []).topics[0]
        let real = Topic(id: guessed.id, name: "X", colorIndex: 4, order: 9, createdAt: 1, updatedAt: 1)
        let out = KnowledgeMerge.merge(KnowledgeEnvelope(items: [guessed]), KnowledgeEnvelope(items: [real])).envelope
        XCTAssertEqual(out.items[0].colorIndex, 4)
    }
}

final class RetrievalAuditTests: XCTestCase {
    private func index() -> SearchIndex {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("idx-\(UUID().uuidString).sqlite")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return SearchIndex(url: url)
    }

    /// 单篇范围：即使别的文献有大量更靠前的命中，也要能查到这一篇
    func testSingleDocScopeIsNotStarvedByOtherDocs() {
        let idx = index()
        let noise = (0..<200).map { SearchIndex.CardSnapshot(id: "n\($0)", docId: "other", page: 1, text: "covariance covariance covariance") }
        let target = SearchIndex.CardSnapshot(id: "t", docId: "mine", page: 2, text: "a longer passage where covariance is mentioned only once among many other words")
        idx.rebuildNow(docs: [], cards: noise + [target])
        XCTAssertEqual(idx.hybridSync("covariance", docIds: ["mine"]).map(\.ref), ["t"])
        XCTAssertEqual(idx.hybridSync("covariance", docIds: []), [])
    }

    /// 问书库只引用原文段落，不把知识卡（含 AI 解读）当依据
    func testPagesOnlyExcludesCards() {
        let idx = index()
        idx.rebuildNow(docs: [], cards: [.init(id: "c", docId: "d", page: 1, text: "covariance gloss")])
        XCTAssertEqual(idx.hybridSync("covariance", docIds: ["d"]).count, 1)
        XCTAssertEqual(idx.hybridSync("covariance", docIds: ["d"], pagesOnly: true), [])
    }

    func testChineseQuestionIsSplitIntoTrigrams() {
        let terms = SearchIndex.searchTerms("协方差矩阵怎么估计？ERC 组合")
        XCTAssertTrue(terms.contains("协方差"))
        XCTAssertTrue(terms.contains("ERC"))
        XCTAssertFalse(terms.contains("协方差矩阵怎么估计"))
        let idx = index()
        idx.rebuildNow(docs: [], cards: [.init(id: "c", docId: "d", page: 1, text: "样本协方差矩阵误差很大")])
        XCTAssertEqual(idx.hybridSync("请问协方差怎么估计？", docIds: nil).count, 1)
    }

    /// 中文提问补充英文术语后能命中英文原文
    func testExtraTermsBridgeLanguages() {
        let idx = index()
        idx.rebuildNow(docs: [], cards: [.init(id: "c", docId: "d", page: 1, text: "sample covariance is noisy")])
        XCTAssertEqual(idx.hybridSync("估计误差有多大", docIds: nil).count, 0)
        XCTAssertEqual(idx.hybridSync("估计误差有多大", docIds: nil, extra: ["covariance"]).count, 1)
    }

    /// 没变的卡片重建后保留原行（向量不用重算）
    func testUnchangedCardsKeepTheirRows() {
        let idx = index()
        let a = SearchIndex.CardSnapshot(id: "a", docId: "d", page: 1, text: "covariance alpha")
        idx.rebuildNow(docs: [], cards: [a])
        let before = idx.hybridSync("alpha", docIds: nil).first?.rowid
        idx.rebuildNow(docs: [], cards: [a, .init(id: "b", docId: "d", page: 1, text: "covariance beta")])
        XCTAssertEqual(idx.hybridSync("alpha", docIds: nil).first?.rowid, before)
        idx.rebuildNow(docs: [], cards: [])
        XCTAssertTrue(idx.hybridSync("covariance", docIds: nil).isEmpty)
    }
}

final class AnswerAuditTests: XCTestCase {
    func testCommaCitations() {
        let (parts, order) = AnswerParser.parse("结论[1, 3]。再说[2]")
        XCTAssertEqual(order, [1, 3, 2])
        XCTAssertEqual(parts.map(\.text).joined(), "结论。再说")
    }

    func testInvalidCitationsAreRemovedAndUncitedAnswersRejected() {
        XCTAssertEqual(AnswerParser.validated("甲[1]乙[9]。", sources: 2), "甲[1]乙。")
        XCTAssertNil(AnswerParser.validated("没有引用的论断。", sources: 3))
        XCTAssertNil(AnswerParser.validated("编造[7]。", sources: 3))
        XCTAssertNil(AnswerParser.validated("NO_EVIDENCE", sources: 3))
    }

    @MainActor
    func testFollowUpGetsConversationContextWithoutCitations() {
        var s = AskSession(id: "s", title: "", scope: AskScope(type: .all, ids: []), messages: [], createdAt: 0, updatedAt: 0)
        XCTAssertEqual(LibraryStore.conversationContext(s), "")
        s.messages = [AskMessage(id: "1", role: "user", text: "RIE 是什么", citations: []),
                      AskMessage(id: "2", role: "assistant", text: "旋转不变估计[1]。", citations: [])]
        let c = LibraryStore.conversationContext(s)
        XCTAssertTrue(c.contains("RIE 是什么"))
        XCTAssertTrue(c.contains("旋转不变估计。"))
    }

    @MainActor
    func testCSVDoesNotExecuteFormulas() {
        let sheet = MatrixSheet(topicId: "t", dimensions: [MatrixDimension(key: "k", title: "K")],
                                cells: [MatrixCell(docId: "a", dimensionKey: "k", value: "=HYPERLINK(\"http://x\")", page: nil, model: nil, createdAt: 0)],
                                synthesis: nil, oneLiners: nil, updatedAt: 0)
        let d = Doc(id: "a", title: "T", authors: ["A B"], year: 2020, type: "paper", venue: "", topics: [], tags: [], abstract: "",
                    status: "unread", rating: 0, favorite: false, notes: "", pages: 1)
        XCTAssertTrue(LibraryStore.csv(sheet: sheet, docs: [d]).contains("\"'=HYPERLINK"))
    }
}

@MainActor
final class StoreAuditTests: XCTestCase {
    /// 连续删除两批，撤销后一批只恢复后一批
    func testUndoRestoresOnlyItsOwnBatch() throws {
        let store = LibraryStore()
        let ids = ["audit-a", "audit-b"]
        for id in ids {
            store.data.docs[id] = Doc(id: id, title: id, authors: [], year: nil, type: "paper", venue: "", topics: [], tags: [], abstract: "",
                                      status: "unread", rating: 0, favorite: false, notes: "", pages: 1)
            store.data.order.append(id)
        }
        defer { store.delete(ids); store.flushNow() }
        store.toasts = []
        store.delete(["audit-a"])
        store.delete(["audit-b"])
        store.toasts.last?.undo?()
        XCTAssertNil(store.data.docs["audit-a"])
        XCTAssertNotNil(store.data.docs["audit-b"])
    }

    func testMatrixConcurrencyGate() async {
        let run = MatrixRunState()
        for _ in 0..<3 { await run.acquire() }
        var entered = false
        let t = Task { await run.acquire(); entered = true }
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertFalse(entered)
        run.release()
        await t.value
        XCTAssertTrue(entered)
    }
}
