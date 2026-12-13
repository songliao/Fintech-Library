import XCTest
@testable import FintechLibrary

/// M2：G-12 地图布局、T-A2 引用匹配、G-11 同方法连线
final class AtlasLayoutTests: XCTestCase {
    let region = CGRect(x: 324, y: 96, width: 618, height: 826)

    func docs(_ n: Int, topic: String = "t1") -> [AtlasLayout.DocInput] {
        (0..<n).map { .init(id: "d\($0)", topicIds: [topic]) }
    }

    func testNodesStayInsideRegionAndAvoidPanels() {
        let r = AtlasLayout.compute(topics: ["t1", "t2", "t3"],
                                    docs: docs(6) + docs(5, topic: "t2").map { .init(id: "x" + $0.id, topicIds: $0.topicIds) },
                                    region: region)
        for p in r.docs.values { XCTAssertTrue(region.contains(p), "节点越界：\(p)") }
        for p in r.topics.values { XCTAssertTrue(region.contains(p)) }
    }

    /// 胶囊（半宽约 125）不伸进两侧面板（区域外还有 30 的间隔）
    func testTopicCapsulesStayClearOfPanels() {
        let r = AtlasLayout.compute(topics: ["a", "b", "c", "d", "e"], docs: docs(3, topic: "a"), region: region)
        for p in r.topics.values {
            XCTAssertLessThanOrEqual(p.x + 125, region.maxX + 30)
            XCTAssertGreaterThanOrEqual(p.x - 125, region.minX - 30)
        }
    }

    func testDeterministic() {
        let a = AtlasLayout.compute(topics: ["t1"], docs: docs(8), region: region)
        let b = AtlasLayout.compute(topics: ["t1"], docs: docs(8), region: region)
        XCTAssertEqual(a, b)
    }

    func testNodesDoNotOverlapBadly() {
        let r = AtlasLayout.compute(topics: ["t1", "t2"], docs: docs(10), region: region)
        let pts = Array(r.docs.values)
        var close = 0
        for i in pts.indices { for j in pts.indices where j > i {
            if hypot(pts[i].x - pts[j].x, pts[i].y - pts[j].y) < 40 { close += 1 }
        } }
        XCTAssertLessThanOrEqual(close, 1)
    }

    func testFoldsTopicOverTwelve() {
        let r = AtlasLayout.compute(topics: ["t1"], docs: docs(20), region: region)
        XCTAssertEqual(r.folds.count, 1)
        XCTAssertEqual(r.docs.count + r.folds[0].hidden.count, 20)
        XCTAssertEqual(r.docs.count, AtlasLayout.foldLimit - 1)
        let expanded = AtlasLayout.compute(topics: ["t1"], docs: docs(20), region: region, expanded: ["t1"])
        XCTAssertTrue(expanded.folds.isEmpty)
        XCTAssertEqual(expanded.docs.count, 20)
    }
}

final class CitationMatcherTests: XCTestCase {
    let ff93 = CitationMatcher.Candidate(id: "ff93", title: "Common risk factors in the returns on stocks and bonds",
                                         surname: "Fama", year: 1993, doi: "10.1016/0304-405X(93)90023-5")
    let hlz = CitationMatcher.Candidate(id: "hlz16", title: "...and the Cross-Section of Expected Returns",
                                        surname: "Harvey", year: 2016, doi: nil)
    let lw04 = CitationMatcher.Candidate(id: "lw04", title: "Honey, I Shrunk the Sample Covariance Matrix",
                                         surname: "Ledoit", year: 2004, doi: nil)

    func testReferenceSectionAndTitleMatch() {
        let pages = ["Intro text mentions Fama.", "References\nFama, E. F., French, K. R., 1993. Common risk fac-\ntors in the returns on stocks and bonds. JFE 33, 3–56.\n"]
        let refs = CitationMatcher.referenceSection(pages)
        XCTAssertFalse(refs.contains("Intro text"))
        let m = CitationMatcher.match(references: refs, candidates: [ff93, lw04], selfID: "gkx20")
        XCTAssertEqual(m.map(\.id), ["ff93"])
        XCTAssertEqual(m.first?.confidence, 95)
    }

    func testAuthorYearWindowMatch() {
        let refs = "Harvey, C., Liu, Y., Zhu, H. (2016). The cross-section of expected returns. Review of Financial Studies."
        let m = CitationMatcher.match(references: refs, candidates: [hlz, ff93], selfID: "x")
        XCTAssertEqual(m.map(\.id), ["hlz16"])
    }

    func testDOIAndNoSelfMatch() {
        let refs = "doi:10.1016/0304-405x(93)90023-5"
        XCTAssertEqual(CitationMatcher.match(references: refs, candidates: [ff93], selfID: "a").first?.confidence, 98)
        XCTAssertTrue(CitationMatcher.match(references: refs, candidates: [ff93], selfID: "ff93").isEmpty)
    }

    func testNoFalsePositiveOnSurnameOnly() {
        let refs = "Fama, E. (1970). Efficient capital markets: a review of theory and empirical work."
        XCTAssertTrue(CitationMatcher.match(references: refs, candidates: [ff93], selfID: "x").isEmpty)
    }
}

final class MethodEdgeTests: XCTestCase {
    func testSharedMethodCreatesLabeledPair() {
        var a = Doc(id: "a", title: "A", authors: [], year: nil, type: "paper", venue: "", topics: [], tags: [],
                    abstract: "", status: "unread", rating: 0, favorite: false, notes: "", pages: 1)
        var b = a; b.id = "b"
        var c = a; c.id = "c"
        a.methods = ["收缩估计", "OLS"]
        b.methods = ["收缩估计"]
        c.methods = ["聚类"]
        let pairs = AtlasMapView.methodPairs([a, b, c])
        XCTAssertEqual(pairs.count, 1)
        XCTAssertEqual(pairs.first?.2, "收缩估计")
    }
}
