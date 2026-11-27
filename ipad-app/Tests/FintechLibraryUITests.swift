import XCTest

final class FintechLibraryUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        // 文献不入 bundle：测试时从本机磁盘目录 seed（仅 DEBUG 生效）
        app.launchEnvironment["FLIB_SEED_DIR"] = "/Users/liaosong/Fintech-Library/ipad-app/Seed"
        // 每次运行重置资料库（清空本机 + iCloud 容器后按种子重建），保证可复现
        app.launchArguments.append("-resetStore")
        app.launch()
    }

    /// iPhone 等窄屏（NavigationSplitView 侧栏默认收起、部分操作在菜单里）
    private var isCompact: Bool { app.frame.width < 600 }

    /// 滚动直到元素可点（LazyVGrid 惰性实例化，屏外元素不在可达层级中）
    @discardableResult
    private func scrollTo(_ element: XCUIElement, maxSwipes: Int = 12) -> Bool {
        for _ in 0..<maxSwipes where !(element.exists && element.isHittable) {
            app.swipeUp()
        }
        return element.exists
    }

    /// 切换 Tab：iPadOS 26 玻璃 tab bar 不一定暴露为 TabBar 类型，buttons 兜底
    private func tapTab(_ label: String) {
        let bar = app.tabBars.firstMatch
        if bar.waitForExistence(timeout: 2), bar.buttons[label].exists {
            bar.buttons[label].tap()
            return
        }
        let b = app.buttons[label].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 5), "Tab \(label) 未找到")
        b.tap()
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testBrowseSearchAndDetail() throws {
        XCTAssertTrue(app.navigationBars["学术骇客"].waitForExistence(timeout: 10))
        shot("01-grid")
        tapTab("搜索")
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("correlation")
        sleep(1)
        shot("02-search")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH '1 篇文献'")).firstMatch.waitForExistence(timeout: 5))
        search.buttons["Clear text"].tap()
        sleep(1)
        tapTab("书库")
        sleep(1)
        if !isCompact {
            app.buttons["论文"].firstMatch.tap()
            sleep(1)
            shot("03-type-chip")
            app.buttons["全部类型"].firstMatch.tap()
            sleep(1)
        }
        let toolkitCard = app.staticTexts["A Tool Kit for Factor-Mimicking Portfolios"]
        XCTAssertTrue(scrollTo(toolkitCard), "目标文献卡片应滚动可达")
        toolkitCard.tap()
        XCTAssertTrue(app.staticTexts["文献详情"].waitForExistence(timeout: 5))
        shot("04-detail")
        app.buttons["关闭"].tap()
        sleep(1)
    }

    func testCachedReaderCollapseAndPDF() throws {
        XCTAssertTrue(app.navigationBars["学术骇客"].waitForExistence(timeout: 10))
        tapTab("搜索")
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("correlation")
        sleep(1)
        app.staticTexts["Cleaning Correlation Matrices"].tap()
        XCTAssertTrue(app.staticTexts["文献详情"].waitForExistence(timeout: 5))
        let read = app.buttons["读重排版"].firstMatch
        XCTAssertTrue(read.waitForExistence(timeout: 5))
        read.tap()
        XCTAssertTrue(app.staticTexts["已缓存 · 零 token"].waitForExistence(timeout: 10))
        sleep(2)
        shot("05-ai-cached")
        app.swipeUp()
        sleep(1)
        app.swipeUp()
        sleep(1)
        shot("05b-math")
        app.swipeUp()
        sleep(1)
        app.swipeUp()
        sleep(1)
        shot("05c-figs")
        let figLink = app.links["原文第 5 页 ↗"].firstMatch
        XCTAssertTrue(figLink.waitForExistence(timeout: 5), "figure original-page anchor should be injected")
        // WKWebView exposes off-screen DOM links as existing — scroll until truly on screen.
        for _ in 0..<40 where !figLink.isHittable {
            app.swipeUp()
            sleep(1)
        }
        XCTAssertTrue(figLink.isHittable, "figure link should be scrolled into view before tap")
        shot("05d-fig")
        figLink.tap()
        XCTAssertTrue(app.staticTexts["PDF 原文 · 6 页"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["第 5 / 6 页"].waitForExistence(timeout: 5))
        sleep(1)
        shot("05e-fig-link-pdf")
        app.buttons["关闭 PDF 阅读"].tap()
        sleep(1)
        if isCompact {
            app.buttons["更多操作"].firstMatch.tap()
            app.buttons["收起顶栏，全屏阅读"].tap()
        } else {
            app.buttons["收起顶栏，全屏阅读"].tap()
        }
        sleep(1)
        shot("06-ai-collapsed")
        XCTAssertTrue(app.buttons["展开顶栏"].waitForExistence(timeout: 5))
        app.buttons["展开顶栏"].tap()
        sleep(1)
        app.buttons["纸面"].tap()
        sleep(1)
        shot("07-ai-paper")
        app.buttons["纸面"].tap()
        app.buttons["PDF 原文"].tap()
        XCTAssertTrue(app.staticTexts["PDF 原文 · 6 页"].waitForExistence(timeout: 8))
        sleep(2)
        shot("08-pdf")
        app.buttons["下一页"].tap()
        XCTAssertTrue(app.staticTexts["第 2 / 6 页"].waitForExistence(timeout: 5))
        app.buttons["下一页"].tap()
        XCTAssertTrue(app.staticTexts["第 3 / 6 页"].waitForExistence(timeout: 5))
        sleep(1)
        shot("08b-pdf-page3")
        app.buttons["缩略图 第 5 页"].tap()
        XCTAssertTrue(app.staticTexts["第 5 / 6 页"].waitForExistence(timeout: 5))
        sleep(1)
        shot("08c-pdf-thumb5")
        if isCompact {
            app.buttons["更多翻页操作"].tap()
            app.buttons["跳转到指定页…"].tap()
            let field = app.alerts.textFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.typeText("2")
            app.alerts.buttons["跳转"].tap()
        } else {
            let jumpField = app.textFields["页码"]
            jumpField.tap()
            jumpField.typeText("2")
            // numberPad 键盘会盖住底栏的「跳转」，先点 PDF 内容区收起键盘
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
            sleep(1)
            app.buttons["跳转"].tap()
        }
        XCTAssertTrue(app.staticTexts["第 2 / 6 页"].waitForExistence(timeout: 5))
        app.buttons["关闭 PDF 阅读"].tap()
        sleep(1)
        app.buttons["关闭阅读页"].tap()
        sleep(1)
    }

    func testBulkDeleteUndoAndSavedView() throws {
        XCTAssertTrue(app.navigationBars["学术骇客"].waitForExistence(timeout: 10))
        app.buttons["批量选择"].tap()
        sleep(1)
        let bulkCard = app.staticTexts["A Tool Kit for Factor-Mimicking Portfolios"]
        XCTAssertTrue(scrollTo(bulkCard), "目标文献卡片应滚动可达")
        bulkCard.tap()
        sleep(1)
        shot("09-select")
        app.buttons["删除"].tap()
        sleep(1)
        shot("10-deleted-toast")
        let undo = app.buttons["撤销"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        undo.tap()
        sleep(1)
        app.buttons["完成"].tap()
        sleep(1)
        // 浏览 Tab：筛选面板可用（原保存视图功能已移除）
        sleep(1)
        tapTab("浏览")
        XCTAssertTrue(app.staticTexts["体例"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["研究主题"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["标签"].waitForExistence(timeout: 5))
        shot("11-browse-tab")
        tapTab("书库")
        sleep(1)
    }
}