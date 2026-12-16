import XCTest
import UIKit

/// M3：读写分屏（T-U6）、iPhone 读写（T-U7）、知识卡（T-D3 / G-13 / G-14）
final class V3ReaderUITests: XCTestCase {
    var app: XCUIApplication!
    private var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    static let p1 = "We document that a small set of common factors explains much of the variation in stock and bond returns."
    static let p2 = "To mimic the risk factors related to size and book-to-market equity, we form six portfolios from the intersection of two size groups."

    /// 复制种子库，并给第一篇文献写一份 AI 重排缓存（UI 测试不联网）
    private func launch(html custom: String? = nil) throws {
        continueAfterFailure = false
        guard let src = ProcessInfo.processInfo.environment["FLIB_SEED_DIR"], !src.isEmpty else {
            throw XCTSkip("需要 FLIB_SEED_DIR 种子目录")
        }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("v3-reader-\(UUID().uuidString)")
        try fm.copyItem(at: URL(fileURLWithPath: src), to: dir)
        addTeardownBlock { try? fm.removeItem(at: dir) }
        let seed = try JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("seed.json"))) as! [String: Any]
        let first = (seed["order"] as! [String])[0]
        let cache = dir.appendingPathComponent("cache", isDirectory: true)
        try fm.createDirectory(at: cache, withIntermediateDirectories: true)
        let html = custom ?? "<h2>1. Introduction</h2><p>\(Self.p1)</p><p>\(Self.p2)</p><p>SMB (small minus big) is the difference between the average return on the three small-stock portfolios and the average return on the three big-stock portfolios.</p>"
        try Data(html.utf8).write(to: cache.appendingPathComponent(first + ".html"))
        let meta: [String: Any] = ["v": 1, "model": "deepseek-chat", "createdAt": 1795609507802, "chunks": 1, "pages": 3,
                                   "chars": html.count, "truncated": false, "figs": [:]]
        try JSONSerialization.data(withJSONObject: meta).write(to: cache.appendingPathComponent(first + ".json"))
        app = XCUIApplication()
        app.launchEnvironment["FLIB_SEED_DIR"] = dir.path
        app.launchEnvironment["FLIB_UI_TEST"] = "1"
        app.launchArguments += ["-resetStore", "-appTheme", "light"]
        app.launch()
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func button(_ label: String) -> XCUIElement { app.buttons[label].firstMatch }
    private func text(_ s: String) -> XCUIElement { app.staticTexts[s].firstMatch }
    private func contains(_ s: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch
    }

    func testPadSplitReaderCaptureAndCards() throws {
        guard !isPhone else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        try launch()
        button("读写分屏").tap()
        XCTAssertTrue(contains("AI 重排 · 第").waitForExistence(timeout: 8))
        XCTAssertTrue(contains("主题笔记").exists)
        XCTAssertTrue(text("拖入段落自动生成知识卡：原句 + AI 一句话解读 + 来源页码").exists)
        XCTAssertFalse(text("研究工作台").exists, "读写分屏不显示侧栏")
        let para = app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'We document'")).firstMatch
        XCTAssertTrue(para.waitForExistence(timeout: 8))
        sleep(1)
        shot("m3-ipad-reader")

        // G-13 长按 → 菜单 → 收进知识卡
        para.press(forDuration: 0.9)
        XCTAssertTrue(button("收进知识卡").waitForExistence(timeout: 3))
        shot("m3-ipad-para-menu")
        button("收进知识卡").tap()
        XCTAssertTrue(text("已生成知识卡（原句 + AI 解读 + 页码）").waitForExistence(timeout: 3))
        XCTAssertTrue(contains("“We document").waitForExistence(timeout: 3))
        XCTAssertTrue(contains("需要先设置 API Key 才能生成解读").waitForExistence(timeout: 3))
        shot("m3-ipad-captured")

        // 拖拽第二段到右栏（系统拖放）
        let para2 = app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'To mimic'")).firstMatch
        para2.press(forDuration: 1.2, thenDragTo: text("拖入段落自动生成知识卡：原句 + AI 一句话解读 + 来源页码"))
        XCTAssertTrue(contains("“To mimic").waitForExistence(timeout: 4), "拖段落到右栏生成知识卡")
        XCTAssertFalse(button("拷贝").exists, "拖动后长按菜单应收起")
        shot("m3-ipad-dropped")

        // G-14「＋」→ 新建概念卡
        button("新建知识卡").tap()
        XCTAssertTrue(button("新建概念卡").waitForExistence(timeout: 3))
        XCTAssertTrue(text("摘录卡请从左侧拖入段落创建。").exists)
        shot("m3-ipad-noteadd")
        button("新建概念卡").tap()
        XCTAssertTrue(app.staticTexts["新建知识卡"].waitForExistence(timeout: 3))
        let field = app.textFields["概念名称与释义"].exists ? app.textFields["概念名称与释义"] : app.textViews.firstMatch
        field.tap()
        field.typeText("Mimicking portfolio: long-short returns proxy a risk factor")
        shot("m3-ipad-card-editor")
        button("完成").tap()
        XCTAssertTrue(contains("Mimicking portfolio").waitForExistence(timeout: 3))

        // 编辑 → 删除（可撤销）
        contains("Mimicking portfolio").tap()
        XCTAssertTrue(app.staticTexts["编辑知识卡"].waitForExistence(timeout: 3))
        button("删除知识卡").tap()
        XCTAssertTrue(text("已删除知识卡").waitForExistence(timeout: 3))
        // 撤销在单元测试里覆盖（DeleteUndoTests）；这里只验证删除生效
        XCTAssertFalse(contains("Mimicking portfolio").waitForExistence(timeout: 2))

        // 模式切换
        button("对照").tap()
        XCTAssertTrue(contains("需要先设置 API Key 才能翻译").waitForExistence(timeout: 5))
        shot("m3-ipad-dual-nokey")
        button("原文").tap()
        XCTAssertTrue(contains("原文 · 第").waitForExistence(timeout: 5))
        sleep(1)
        shot("m3-ipad-orig")
        button("重排").tap()
        button("返回").tap()
        XCTAssertTrue(text("研究工作台").waitForExistence(timeout: 3))
    }

    /// 重排里 KaTeX 解析不了的方程组写法（R1–R9），修补后都要渲染成公式，不能露出 TeX 源码
    static let formulaCases = [
        #"<h2>2. Formulas</h2><p>R1 numbered rows:</p><p>\[\begin{aligned} r_t &= \alpha + \beta f_t \tag{1} \\ \sigma_t^2 &= \omega + \gamma \epsilon_{t-1}^2 \tag{2}\end{aligned}\]</p>"#,
        #"<p>R2 next to another formula: we have \[ x = 1 \] and \begin{aligned} a &= b + c \\ d &= e \end{aligned}</p>"#,
        #"<p>R3 row spacing: \begin{aligned} a &= b \\[4pt] d &= e \end{aligned}</p>"#,
        #"<p>R4 number after the block: \begin{aligned} E[R_i] &= R_f + \beta_i \lambda \\ \lambda &> 0 \end{aligned} \tag{3}</p>"#,
        #"<p>R5 less-than:</p><p>\[\begin{aligned} i &<j \\ 0 &<n\le N \end{aligned}\]</p>"#,
        #"<p>R6 split:</p><p>\[\begin{aligned} u &= v \\<br> w &= z \end{aligned}\]</p><p>\[\begin{aligned} p &= q \\</p><p> s &= t \end{aligned}\]</p>"#,
        #"<pre>\[\begin{aligned} m &= n \\ k &= l \end{aligned}\]</pre>"#,
        #"<p>R8 label:</p><p>\[\begin{align} f &= g \label{eq:f} \\ \intertext{and} h &= i \end{align}\]</p>"#,
        #"<p>R9 cut between chunks: \begin{aligned} y &= \theta x \\ z &= y^2</p>"#,
    ].joined()

    func testPadReflowFormulasRender() throws {
        guard !isPhone else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        try launch(html: "<h2>1. Introduction</h2><p>\(Self.p1)</p>" + Self.formulaCases)
        button("读写分屏").tap()
        XCTAssertTrue(contains("AI 重排 · 第").waitForExistence(timeout: 8))
        XCTAssertTrue(app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'R1 numbered'")).firstMatch.waitForExistence(timeout: 8))
        sleep(2)
        shot("mathfix-ipad-1")
        app.webViews.firstMatch.swipeUp()
        sleep(1)
        shot("mathfix-ipad-2")
        app.webViews.firstMatch.swipeUp()
        sleep(1)
        shot("mathfix-ipad-3")
        let raw = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS 'begin{' OR label CONTAINS 'end{' OR label CONTAINS '\\\\tag'"))
        XCTAssertEqual(raw.count, 0, raw.allElementsBoundByIndex.map(\.label).joined(separator: " | "))
    }

    func testPhoneReflowFormulasRender() throws {
        guard isPhone else { throw XCTSkip("iPhone only") }
        try launch(html: "<h2>1. Introduction</h2><p>\(Self.p1)</p>" + Self.formulaCases)
        button("书库").tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Thermal Equilibrium'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'R1 numbered'")).firstMatch.waitForExistence(timeout: 8))
        sleep(2)
        for i in 1...4 {
            shot("mathfix-iphone-\(i)")
            app.webViews.firstMatch.swipeUp()
            sleep(1)
        }
        let raw = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS 'begin{' OR label CONTAINS 'end{' OR label CONTAINS '\\\\tag'"))
        XCTAssertEqual(raw.count, 0, raw.allElementsBoundByIndex.map(\.label).joined(separator: " | "))
    }

    func testPadPortraitReader() throws {
        guard !isPhone else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .portrait
        try launch()
        button("显示侧栏").tap()
        button("读写分屏").tap()
        XCTAssertTrue(contains("AI 重排 · 第").waitForExistence(timeout: 8))
        sleep(2)
        shot("m3-ipadp-reader")
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func testPhoneReaderTapCaptureAndHighlight() throws {
        guard isPhone else { throw XCTSkip("iPhone only") }
        try launch()
        button("书库").tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Thermal Equilibrium'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(contains(" · p.").waitForExistence(timeout: 5))
        XCTAssertFalse(button("比较").isHittable, "阅读时不显示标签栏")
        let para = app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'We document'")).firstMatch
        XCTAssertTrue(para.waitForExistence(timeout: 8))
        sleep(1)
        shot("m3-iphone-reader")

        button("收进知识卡 · 0").tap()
        XCTAssertTrue(text("轻点段落即可收进知识卡").waitForExistence(timeout: 3))
        para.tap()
        XCTAssertTrue(text("已生成知识卡（原句 + AI 解读 + 页码）").waitForExistence(timeout: 3))
        XCTAssertTrue(button("收进知识卡 · 1").waitForExistence(timeout: 3))
        shot("m3-iphone-captured")

        button("高亮").tap()
        XCTAssertTrue(text("高亮模式：轻点段落标黄，不生成知识卡").waitForExistence(timeout: 3))
        app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'To mimic'")).firstMatch.tap()
        sleep(1)
        XCTAssertTrue(button("收进知识卡 · 1").exists, "高亮模式不生成知识卡")
        shot("m3-iphone-highlight")
        button("返回").tap()
        XCTAssertTrue(text("书库").waitForExistence(timeout: 3))
    }
}
