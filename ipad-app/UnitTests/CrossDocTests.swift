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
