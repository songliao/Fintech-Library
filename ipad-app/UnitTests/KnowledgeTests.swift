import XCTest
@testable import FintechLibrary

/// M1 底座单元测试：T-D1/T-D2/T-D8/T-D9 迁移与合并、G-34 简称、T-D5 检索索引、G-33 删除连带处理
final class MigrationTests: XCTestCase {
    /// v1.8 的 library.json 片段（没有 schemaVersion / topicIds / triage）
    static let v1JSON = """
    {
      "order": ["ff93.pdf", "gkx20.pdf", "note.pdf"],
      "docs": {
        "ff93.pdf": {"title": "Common risk factors", "authors": ["Eugene F. Fama", "Kenneth R. French"], "year": 1993,
                     "type": "paper", "venue": "JFE", "topics": ["因子投资", "资产定价"], "tags": ["SMB"], "abstract": "",
                     "status": "read", "rating": 0, "favorite": false, "notes": "", "pages": 56},
        "gkx20.pdf": {"title": "Empirical Asset Pricing via ML", "authors": ["Shihao Gu", "Bryan Kelly", "Dacheng Xiu"], "year": 2020,
                      "type": "paper", "venue": "RFS", "topics": ["机器学习", "因子投资"], "tags": [], "abstract": "",
                      "status": "unread", "rating": 0, "favorite": false, "notes": "", "pages": 48},
        "note.pdf": {"title": "随手记", "authors": [], "type": "paper", "venue": "", "topics": [], "tags": [], "abstract": "",
                     "status": "unread", "rating": 0, "favorite": false, "notes": "", "pages": 2}
      }
    }
    """

    func decodeV1() throws -> LibraryData {
        var data = try JSONDecoder().decode(LibraryData.self, from: Data(Self.v1JSON.utf8))
        for k in data.docs.keys { data.docs[k]?.id = k }
        return data
    }

    func testMigrationCreatesTopicEntitiesWithoutLosingMembership() throws {
        let v1 = try decodeV1()
        let r = KnowledgeMigration.migrate(v1, existing: [], now: 100)
        XCTAssertTrue(r.changed)
        XCTAssertEqual(r.data.schemaVersion, 2)
        XCTAssertEqual(r.topics.map(\.name), ["因子投资", "资产定价", "机器学习"])
        XCTAssertEqual(r.topics.map(\.colorIndex), [0, 1, 2])
        for (id, doc) in r.data.docs {
            let names = (doc.topicIds ?? []).compactMap { tid in r.topics.first { $0.id == tid }?.name }
            XCTAssertEqual(names, v1.docs[id]!.topics, "主题归属必须不变：\(id)")
            XCTAssertEqual(doc.topics, v1.docs[id]!.topics, "旧字段保留，便于回滚")
        }
        XCTAssertEqual(r.data.docs["ff93.pdf"]?.triage?.status, .accepted)
        XCTAssertEqual(r.data.docs["note.pdf"]?.triage?.status, .pending)
    }

    func testMigrationIsIdempotentAndDeterministicAcrossDevices() throws {
        let v1 = try decodeV1()
        let a = KnowledgeMigration.migrate(v1, existing: [], now: 1)
        let b = KnowledgeMigration.migrate(v1, existing: [], now: 2)
        XCTAssertEqual(a.topics.map(\.id), b.topics.map(\.id), "两台设备各自迁移得到相同的主题 id")
        let again = KnowledgeMigration.migrate(a.data, existing: a.topics, now: 3)
        XCTAssertFalse(again.changed)
    }

    func testOldAppCanStillReadMigratedLibrary() throws {
        let r = KnowledgeMigration.migrate(try decodeV1(), existing: [])
        let raw = try JSONEncoder().encode(r.data)
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: raw) as? [String: Any])
        let docs = try XCTUnwrap(obj["docs"] as? [String: [String: Any]])
        XCTAssertEqual(docs["ff93.pdf"]?["topics"] as? [String], ["因子投资", "资产定价"])
        // 回读（新旧解码器都只依赖 order/docs 与原有键）
        let back = try JSONDecoder().decode(LibraryData.self, from: raw)
        XCTAssertEqual(back.order, r.data.order)
        XCTAssertEqual(back.schemaVersion, 2)
    }

    func testTopicAddedByOldAppAfterMigrationGetsEntity() throws {
        let r = KnowledgeMigration.migrate(try decodeV1(), existing: [])
        var data = r.data
        data.docs["note.pdf"]?.topics = ["行为金融"]  // 旧版 App 回滚期间写入
        let r2 = KnowledgeMigration.migrate(data, existing: r.topics)
        let t = try XCTUnwrap(r2.topics.first { $0.name == "行为金融" })
        XCTAssertEqual(r2.data.docs["note.pdf"]?.topicIds, [t.id])
    }

    func testUnknownTriageDoesNotBreakDecoding() throws {
        let json = #"{"order":["a"],"docs":{"a":{"title":"x","triage":{"status":"weird"}}}}"#
        let data = try JSONDecoder().decode(LibraryData.self, from: Data(json.utf8))
        XCTAssertNil(data.docs["a"]?.triage)
    }
}

final class MergeTests: XCTestCase {
    func card(_ id: String, _ text: String, _ t: Double) -> KnowledgeCard {
        KnowledgeCard(id: id, kind: .concept, topicId: nil, text: text, createdAt: 0, updatedAt: t)
    }

    func testLastWriterWinsAndLoserIsKept() {
        let a = KnowledgeEnvelope(items: [card("1", "本机", 10)])
        let b = KnowledgeEnvelope(items: [card("1", "另一台", 20), card("2", "新卡", 5)])
        let out = KnowledgeMerge.merge(a, b)
        XCTAssertEqual(out.envelope.items.first { $0.id == "1" }?.text, "另一台")
        XCTAssertEqual(out.envelope.items.count, 2)
        XCTAssertEqual(out.losers.map(\.text), ["本机"])
    }

    func testTombstoneRemovesOnlyOlderEdits() {
        let now = nowStamp()
        let a = KnowledgeEnvelope(items: [card("1", "x", now - 100), card("2", "y", now + 50)])
        let b = KnowledgeEnvelope<KnowledgeCard>(items: [], deleted: ["1": now, "2": now])
        let out = KnowledgeMerge.merge(a, b)
        XCTAssertEqual(out.envelope.items.map(\.id), ["2"], "删除之后又被编辑的卡片保留")
    }

    func testFileIOMergesConcurrentWriter() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let io = KnowledgeFileIO(dir: dir)
        io.bootstrap()
        // 另一台设备先写入卡片 B
        try io.write(KnowledgeEnvelope(items: [card("B", "来自 iPhone", 5)]), to: io.cardsURL)
        // 本机只知道卡片 A
        let merged = try io.mergeAndWrite(KnowledgeEnvelope(items: [card("A", "来自 iPad", 6)]), to: io.cardsURL)
        XCTAssertEqual(Set(merged.items.map(\.id)), ["A", "B"])
        XCTAssertEqual(Set(io.read(io.cardsURL, as: KnowledgeCard.self).items.map(\.id)), ["A", "B"])
        try? FileManager.default.removeItem(at: dir)
    }
}

final class AbbrevTests: XCTestCase {
    func testRules() {
        XCTAssertEqual(Abbrev.short(authors: ["Eugene F. Fama", "Kenneth R. French"], year: 1993, title: ""), "Fama 等 1993")
        XCTAssertEqual(Abbrev.short(authors: ["Shihao Gu", "Bryan Kelly", "Dacheng Xiu"], year: 2020, title: ""), "Gu 等 2020")
        XCTAssertEqual(Abbrev.short(authors: ["Ledoit, Olivier"], year: 2004, title: ""), "Ledoit 2004")
        XCTAssertEqual(Abbrev.short(authors: ["张伟", "李四"], year: 2021, title: ""), "张 等 2021")
        XCTAssertEqual(Abbrev.short(authors: [], year: nil, title: "随手记"), "随手记")
    }
}

final class SearchIndexTests: XCTestCase {
    var url: URL!

    override func setUp() {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("idx-\(UUID().uuidString).sqlite")
    }

    override func tearDown() {
        for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + suffix) }
    }

    func snapshot(_ id: String, _ meta: String, sig: String = "1") -> SearchIndex.DocSnapshot {
        .init(id: id, signature: sig, meta: meta, pdf: nil)
    }

    func testGroupsDocsCardsAndPassages() {
        let idx = SearchIndex(url: url)
        idx.rebuildNow(docs: [snapshot("lw04", "Honey, I Shrunk the Sample Covariance Matrix\n协方差收缩"),
                              snapshot("ff93", "Common risk factors")],
                       cards: [.init(id: "c1", docId: "lw04", page: 4, text: "样本协方差误差很大")])
        let r = idx.searchSync("Covariance")
        XCTAssertEqual(r.docs, ["lw04"])
        let zh = idx.searchSync("协方差")
        XCTAssertEqual(zh.docs, ["lw04"])
        XCTAssertEqual(zh.cards.map(\.ref), ["c1"])
        let short = idx.searchSync("收缩")  // 两个字走 LIKE
        XCTAssertEqual(short.docs, ["lw04"])
    }

    func testRemovedDocIsDroppedAndDeletedIndexRebuilds() {
        var idx: SearchIndex? = SearchIndex(url: url)
        idx?.rebuildNow(docs: [snapshot("a", "alpha factor"), snapshot("b", "beta factor")], cards: [])
        idx?.rebuildNow(docs: [snapshot("a", "alpha factor")], cards: [])
        XCTAssertEqual(idx?.searchSync("factor").docs, ["a"])
        idx = nil
        for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + suffix) }
        let fresh = SearchIndex(url: url)
        XCTAssertTrue(fresh.searchSync("alpha").isEmpty)
        fresh.rebuildNow(docs: [snapshot("a", "alpha factor")], cards: [])
        XCTAssertEqual(fresh.searchSync("alpha").docs, ["a"])
    }

    func testChunking() {
        let long = String(repeating: "x", count: 1500)
        let parts = SearchIndex.chunk("短段一\n\n短段二\n\n" + long)
        XCTAssertEqual(parts.first, "短段一 短段二")
        XCTAssertTrue(parts.allSatisfy { $0.count <= 600 })
    }
}

@MainActor
final class DocDeletionTests: XCTestCase {
    func testCardsKeptRelationsRemovedAndUndo() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let k = KnowledgeStore(root: root)
        k.upsertCard(KnowledgeCard(kind: .excerpt, topicId: nil, text: "摘录", source: CardSource(docId: "a", page: 3)))
        k.setCitations(from: "b", to: [(id: "a", confidence: 90, evidence: nil)])
        var sheet = k.matrix(for: "t1")
        sheet.cells = [MatrixCell(docId: "a", dimensionKey: "method", value: "OLS", page: 2, model: nil, createdAt: 0)]
        k.saveMatrix(sheet)

        let snap = k.handleDocsDeleted(["a"])
        XCTAssertEqual(k.cards.first?.sourceDeleted, true)
        XCTAssertTrue(k.relations.isEmpty)
        XCTAssertTrue(k.matrix(for: "t1").cells.isEmpty)

        k.undoDocRemoval(snap)
        XCTAssertNil(k.cards.first?.sourceDeleted)
        XCTAssertEqual(k.citedBy("a"), ["b"])
        XCTAssertEqual(k.matrix(for: "t1").cells.count, 1)
        k.flushAll()
        try? FileManager.default.removeItem(at: root)
    }
}
