import XCTest
@testable import FintechLibrary

/// 重排公式修补：JS 逻辑本身由 scripts/test-math-repair.mjs 覆盖，这里只验证 App 里真的接上了。
final class MathRepairTests: XCTestCase {
    private func meta(_ model: String) -> AICacheMeta {
        AICacheMeta(v: 2, model: model, createdAt: 0, chunks: 1, pages: 1, chars: 0, truncated: false, figs: [:])
    }

    func testScriptIsBundled() {
        XCTAssertNotNil(MathRepair.source)
    }

    func testRepairsBeforeTheBrowserParsesTheHTML() {
        let raw = #"<p>\[\begin{aligned} i &<j \tag{1} \\ d &= e \tag{2} \end{aligned}\]</p>"#
        let out = MathRepair.repairHTML(raw)
        XCTAssertTrue(out.contains("&lt;j"), out)
        XCTAssertTrue(out.contains(#"\begin{align*}"#), out)
        XCTAssertFalse(out.contains(#"\begin{aligned}"#), out)
    }

    func testWrapsBareBlocksNextToOtherFormulas() {
        let raw = #"<p>We have \[ x = 1 \] and \begin{aligned} a &= b \\[4pt] d &= e \end{aligned} \tag{3}</p>"#
        let out = MathRepair.repairHTML(raw)
        XCTAssertTrue(out.contains(#"\[\begin{aligned} a &= b \\[4pt] d &= e \end{aligned} \tag{3}\]"#), out)
    }

    func testPrepareRepairsReflowButNotWebArchives() {
        let raw = #"<pre><code>\begin{aligned} a &= b \end{aligned}</code></pre><p>\(0<n\)</p>"#
        XCTAssertEqual(ReaderContent.prepare(raw, meta: meta("web-import"), id: "w"), raw)
        let reflow = ReaderContent.prepare(raw, meta: meta("deepseek-chat"), id: "r")
        XCTAssertTrue(reflow.contains("0&lt;n"), reflow)
        XCTAssertFalse(reflow.contains("<code>"), reflow)
    }

    func testCleanHTMLIsLeftAlone() {
        let raw = #"<h2>1 Intro</h2><p>Let \(x\in\mathbb{R}\), cost $5, a < b.</p><p>\[ \begin{aligned} a &= b \\ c &= d \end{aligned} \tag{1} \]</p>"#
        XCTAssertEqual(MathRepair.repairHTML(raw), raw)
    }
}

/// 切块不切在公式中间：PDF 里一个方程组是连续几行
final class ReflowChunkTests: XCTestCase {
    func testCutsAtTheLastSentenceEndInsteadOfInsideAnEquation() {
        let prose = String(repeating: "The model is estimated on monthly data. ", count: 20)   // 800 字
        let text = prose + "\nWe therefore have.\n" + "L(θ) = Σ_i log p(x_i)\n+ λ ||θ||²\n= ...\n" + "where λ is the penalty."
        let chunks = AIService.splitChunks(text, limit: 860, maxChunks: 20)
        XCTAssertEqual(chunks.count, 2)
        XCTAssertTrue(chunks[0].hasSuffix("We therefore have.\n"), chunks[0])
        XCTAssertTrue(chunks[1].hasPrefix("L(θ) = Σ_i log p(x_i)\n+ λ ||θ||²"), chunks[1])
    }

    func testPrefersPageMarkers() {
        let text = String(repeating: "x\n", count: 300) + "[[PAGE 2]]\n" + String(repeating: "y\n", count: 100)
        let chunks = AIService.splitChunks(text, limit: 700, maxChunks: 20)
        XCTAssertTrue(chunks[1].hasPrefix("[[PAGE 2]]"), chunks[1])
    }

    func testFallsBackToTheOriginalCutAndKeepsAllText() {
        let text = String(repeating: "no sentence ends here\n", count: 200)
        let chunks = AIService.splitChunks(text, limit: 1000, maxChunks: 20)
        XCTAssertEqual(chunks.joined().trimmingCharacters(in: .newlines), text.trimmingCharacters(in: .newlines))
        XCTAssertTrue(chunks.allSatisfy { $0.count <= 1000 })
    }
}
