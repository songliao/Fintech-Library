import XCTest
@testable import FintechLibrary

/// M3：段落 → 页码、拖拽文本、概念卡、混合召回（T-D5）
final class ReaderPageMapTests: XCTestCase {
    func testMapsBlocksToPagesAndCarriesForward() {
        let pages = ["1 Introduction We document that a small set of common factors explains much of the variation",
                     "To mimic the risk factors related to size and book-to-market equity, we form six portfolios",
                     "References Fama, E. 1970"]
        let blocks = ["1. Introduction",
                      "We document that a small set of common factors explains much of the variation in returns.",
                      "A short line",
                      "To mimic the risk factors related to size and book-to-market equity, we form six portfolios."]
        XCTAssertEqual(ReaderPageMap.build(blocks: blocks, pages: pages), [1, 1, 1, 2])
    }

    func testHyphenatedPDFTextStillMatches() {
        let pages = ["", "the estimator is com- puted from the Stieltjes transform of the spectrum"]
        XCTAssertEqual(ReaderPageMap.build(blocks: ["The estimator is computed from the Stieltjes transform of the spectrum."], pages: pages), [2])
    }
}

final class CaptureParsingTests: XCTestCase {
    func testParseDrag() {
        let r = ReaderCaptureBridge.parseDrag("fl-seg:12|SMB is the difference")
        XCTAssertEqual(r.seg, 12)
        XCTAssertEqual(r.text, "SMB is the difference")
        let plain = ReaderCaptureBridge.parseDrag("selected text from PDF")
        XCTAssertNil(plain.seg)
        XCTAssertEqual(plain.text, "selected text from PDF")
    }

    func testConceptSplit() {
        let (n, d) = KnowledgeCardView.splitConcept("模拟组合（factor-mimicking portfolio）：用多空组合代理风险因子。")
        XCTAssertEqual(n, "模拟组合（factor-mimicking portfolio）")
        XCTAssertEqual(d, "用多空组合代理风险因子。")
        XCTAssertEqual(KnowledgeCardView.splitConcept("只有名称").1, "")
    }
}

final class HybridRetrievalTests: XCTestCase {
    var url: URL!
    override func setUp() { url = FileManager.default.temporaryDirectory.appendingPathComponent("hy-\(UUID().uuidString).sqlite") }
    override func tearDown() { for s in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + s) } }

    func testScopedFullTextRecall() {
        let idx = SearchIndex(url: url)
        idx.rebuildNow(docs: [.init(id: "a", signature: "1", meta: "A", pdf: nil), .init(id: "b", signature: "1", meta: "B", pdf: nil)],
                       cards: [.init(id: "c1", docId: "a", page: 4, text: "sample covariance matrix is estimated with a lot of error"),
                               .init(id: "c2", docId: "b", page: 2, text: "covariance cleaning with rotationally invariant estimators")])
        let all = idx.hybridSync("covariance", docIds: nil)
        XCTAssertEqual(Set(all.map(\.ref)), ["c1", "c2"])
        let scoped = idx.hybridSync("covariance", docIds: ["b"])
        XCTAssertEqual(scoped.map(\.ref), ["c2"], "范围外的文献不能被召回")
    }

    func testFuse() {
        XCTAssertEqual(Embedder.fuse([[1, 2, 3], [3, 1]]).first, 1)
        XCTAssertEqual(Set(Embedder.fuse([[1], [2]])), [1, 2])
    }

    func testEmbeddingWhenAssetsAvailable() throws {
        guard let a = Embedder.shared.vector("sample covariance estimation error", model: .latin),
              let b = Embedder.shared.vector("errors in estimating the covariance matrix", model: .latin),
              let c = Embedder.shared.vector("the weather is sunny at the beach", model: .latin) else {
            throw XCTSkip("本机嵌入模型资源尚未下载")
        }
        XCTAssertGreaterThan(Embedder.cosine(a.vector, b.vector), Embedder.cosine(a.vector, c.vector))
    }
}

@MainActor
final class DeleteUndoTests: XCTestCase {
    func testDeleteThenRestoreSurvivesFlush() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let k = KnowledgeStore(root: root)
        let card = KnowledgeCard(kind: .concept, topicId: "t", text: "Mimicking portfolio")
        k.upsertCard(card)
        k.flushAll()
        k.deleteCard(card.id)
        k.flushAll()
        XCTAssertTrue(k.cards.isEmpty)
        k.upsertCard(card)   // 撤销
        k.flushAll()
        XCTAssertEqual(k.cards.map(\.text), ["Mimicking portfolio"])
        let reread = KnowledgeStore(root: root)
        XCTAssertEqual(reread.cards.map(\.id), [card.id], "撤销后重新读取仍在")
        try? FileManager.default.removeItem(at: root)
    }
}
