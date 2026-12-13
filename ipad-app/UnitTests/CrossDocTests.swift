import XCTest
@testable import FintechLibrary

/// M4：回答引用解析（T-A6）、矩阵导出（G-20）
final class AnswerParserTests: XCTestCase {
    func testParsesCitationsInFirstAppearanceOrder() {
        let (parts, order) = AnswerParser.parse("影响很大[3]。ERC 相对稳健[1][3]。没有引用的尾巴")
        XCTAssertEqual(order, [3, 1])
        XCTAssertEqual(parts.compactMap(\.cite), [3, 1, 3])
        XCTAssertEqual(parts.map(\.text).joined(), "影响很大。ERC 相对稳健。没有引用的尾巴")
    }

    func testIgnoresNonNumericBrackets() {
        let (parts, order) = AnswerParser.parse("见 [Fama 等 1993] 的结论[2]")
        XCTAssertEqual(order, [2])
        XCTAssertTrue(parts.map(\.text).joined().contains("[Fama 等 1993]"))
    }

    func testStableDropsHalfCitationWhileStreaming() {
        XCTAssertEqual(AnswerParser.stable("结论[1]。下一句[2"), "结论[1]。下一句")
        XCTAssertEqual(AnswerParser.stable("结论[1]"), "结论[1]")
    }
}

@MainActor
final class MatrixExportTests: XCTestCase {
    func doc(_ id: String, _ author: String) -> Doc {
        var d = Doc(id: id, title: "Title \(id)", authors: [author], year: 2020, type: "paper", venue: "J", topics: [], tags: [],
                    abstract: "", status: "unread", rating: 0, favorite: false, notes: "", pages: 1)
        d.topicIds = ["t"]
        return d
    }

    func testMarkdownAndCSVIncludePagesAndEscape() {
        let sheet = MatrixSheet(topicId: "t", dimensions: MatrixDefaults.dimensions, cells: [
            MatrixCell(docId: "a", dimensionKey: "method", value: "OLS | 回归", page: 4, model: nil, createdAt: 0),
            MatrixCell(docId: "a", dimensionKey: "data", value: "1963–1991", page: nil, model: nil, createdAt: 0, edited: true),
        ], synthesis: nil, oneLiners: nil, updatedAt: 0)
        let docs = [doc("a", "Eugene Fama")]
        let md = LibraryStore.markdown(sheet: sheet, docs: docs)
        XCTAssertTrue(md.contains("| Fama 2020 | OLS / 回归 (p.4) | 1963–1991 |  |"))
        XCTAssertEqual(md.split(separator: "\n").count, 3)
        let csv = LibraryStore.csv(sheet: sheet, docs: docs)
        XCTAssertTrue(csv.contains("\"OLS | 回归\",\"4\""))
    }
}

/// M5：AI 用量统计（T-A9）、引用朗读（T-X4）、复合姓简称（G-34）
@MainActor
final class M5Tests: XCTestCase {
    private func defaults() -> UserDefaults {
        let name = "usage-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        return UserDefaults(suiteName: name)!
    }

    func testUsageAccumulatesPerKindAndMonthAndPersists() {
        let d = defaults()
        let usage = AIUsage(defaults: d)
        let nov = Date(timeIntervalSince1970: 1_795_000_000)
        usage.add(1200, kind: .ask)
        usage.add(300, kind: .ask)
        usage.add(500, kind: .matrix)
        usage.add(9000, kind: .reader)
        usage.add(700, kind: .ask, at: nov.addingTimeInterval(-86_400 * 60))
        usage.add(0, kind: .card)
        XCTAssertEqual(usage.tokens(.ask), 1500)
        XCTAssertEqual(usage.total(), 11_000, "合计含重排与翻译（G-36）")
        XCTAssertEqual(AIUsage(defaults: d).tokens(.matrix), 500)
        XCTAssertEqual(AIUsage.thousands(41_500), "41.5")
    }

    func testUsageKeepsTwelveMonths() {
        let usage = AIUsage(defaults: defaults())
        for i in 0..<15 { usage.add(10, kind: .ask, at: Date(timeIntervalSince1970: 1_700_000_000 + Double(i) * 31 * 86_400)) }
        XCTAssertEqual(usage.months.count, 12)
    }

    func testUsageParsing() {
        XCTAssertEqual(AIUsage.tokens(in: ["usage": ["total_tokens": 42]]), 42)
        XCTAssertEqual(AIUsage.tokens(in: ["usage": ["prompt_tokens": 5, "completion_tokens": 7]]), 12)
        XCTAssertNil(AIUsage.tokens(in: ["usage": NSNull()]))
        XCTAssertNil(AIUsage.tokens(in: [:]))
    }

    func testSpokenCitations() {
        let s = AnswerText.spoken("结论一[2]。结论二[1]。") { $0 == 2 ? "Ledoit 等 2004 第 4 页" : nil }
        XCTAssertTrue(s.contains("Ledoit 等 2004 第 4 页"))
        XCTAssertFalse(s.contains("[2]"))
    }

    func testCompoundSurnames() {
        XCTAssertEqual(Abbrev.surname(of: "Marcos López de Prado"), "López de Prado")
        XCTAssertEqual(Abbrev.surname(of: "Laurens van der Maaten"), "van der Maaten")
        XCTAssertEqual(Abbrev.surname(of: "Eugene F. Fama"), "Fama")
    }

    func testEvidenceHighlightsOnlyExistingText() {
        var c = Citation(docId: "a", page: 1, segmentId: nil, quote: "Alpha beta. Gamma delta.")
        c.hit = "Gamma delta"
        let hit = AskSupport.evidence(c, near: "")
        XCTAssertTrue(hit.runs.contains { $0.backgroundColor != nil && String(hit[$0.range].characters) == "Gamma delta" })
        c.hit = "not in the passage"
        let none = AskSupport.evidence(c, near: "")
        XCTAssertFalse(none.runs.contains { $0.backgroundColor != nil })
    }
}
