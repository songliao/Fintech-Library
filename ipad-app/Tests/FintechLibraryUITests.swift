import XCTest
import UIKit

final class FintechLibraryUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        let fm = FileManager.default
        let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let sourceSeed = testsDir.deletingLastPathComponent().appendingPathComponent("Seed", isDirectory: true)
        let testSeed = fm.temporaryDirectory.appendingPathComponent("FintechLibraryUITests-\(UUID().uuidString)", isDirectory: true)
        try fm.copyItem(at: sourceSeed, to: testSeed)
        let pageCache = testSeed.appendingPathComponent("cache/pages/109-2016-Cleaning-Correlation-Matrices.pdf", isDirectory: true)
        try fm.createDirectory(at: pageCache, withIntermediateDirectories: true)
        try Data(contentsOf: testsDir.appendingPathComponent("Fixtures/p2.json"))
            .write(to: pageCache.appendingPathComponent("p2.json"), options: .atomic)
        addTeardownBlock { try? fm.removeItem(at: testSeed) }
        // 文献不入 bundle：测试时从本机磁盘目录 seed（仅 DEBUG 生效）
        app.launchEnvironment["FLIB_SEED_DIR"] = testSeed.path
        app.launchEnvironment["FLIB_UI_TEST"] = "1"
        // 每次运行重置资料库（清空本机 + iCloud 容器后按种子重建），保证可复现
        app.launchArguments.append("-resetStore")
        app.launch()
    }

    /// iPhone 等窄屏（NavigationSplitView 侧栏默认收起、部分操作在菜单里）
    private var isCompact: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    /// 滚动直到元素可点（LazyVGrid 惰性实例化，屏外元素不在可达层级中）
    @discardableResult
    private func scrollTo(_ element: XCUIElement, maxSwipes: Int = 12) -> Bool {
        for _ in 0..<maxSwipes where !(element.exists && element.isHittable) {
            app.swipeUp()
        }
        return element.exists && element.isHittable
    }

    private func readerSwipe(up: Bool) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.82 : 0.25))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.18 : 0.75))
        start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0.3)
    }

    private func paperCard(_ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    }

    private func filterCard(_ section: String, _ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "\(section) \(title)")).firstMatch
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
        XCTAssertTrue(app.navigationBars["书库"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["把值得反复阅读的研究，收进同一间书房。"].exists)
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
        if isCompact {
            app.buttons["Close"].firstMatch.tap()
        }
        tapTab("书库")
        sleep(1)
        shot("03-library-return")
        XCTAssertTrue(app.navigationBars["书库"].waitForExistence(timeout: 5), "应返回书库页")
        let toolkitCard = paperCard("A Tool Kit for Factor-Mimicking Portfolios")
        XCTAssertTrue(scrollTo(toolkitCard), "目标文献卡片应滚动可达")
        toolkitCard.tap()
        XCTAssertTrue(app.staticTexts["文献详情"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["AI图书管理员"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["AI重排"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["编辑"].exists)
        shot("04-detail")
        app.buttons["关闭"].tap()
        sleep(1)
    }

    func testCachedReaderCollapseAndPDF() throws {
        XCTAssertTrue(app.navigationBars["书库"].waitForExistence(timeout: 10))
        tapTab("搜索")
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("correlation")
        sleep(1)
        paperCard("Cleaning Correlation Matrices").tap()
        XCTAssertTrue(app.staticTexts["文献详情"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["AI重排"].exists)
        let read = app.buttons["读重排版"].firstMatch
        XCTAssertTrue(read.waitForExistence(timeout: 5))
        read.tap()
        XCTAssertTrue(app.staticTexts["已缓存 · 零 token"].waitForExistence(timeout: 10))
        sleep(2)
        shot("05-ai-cached")
        app.swipeUp()
        sleep(1)
        XCTAssertTrue(app.buttons["展开顶栏"].waitForExistence(timeout: 3), "上滑应自动隐藏顶栏")
        app.swipeDown()
        sleep(1)
        XCTAssertTrue(app.buttons["关闭阅读页"].waitForExistence(timeout: 3), "下滑应自动恢复顶栏")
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
        let targetY = app.frame.height * 0.45
        for _ in 0..<80 where !figLink.isHittable {
            let frame = figLink.frame
            readerSwipe(up: frame.isNull || frame.midY >= targetY)
            usleep(450_000)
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
        if app.buttons["展开顶栏"].exists { app.buttons["展开顶栏"].tap() }
        sleep(1)
        if isCompact {
            app.buttons["更多阅读操作"].firstMatch.tap()
            app.buttons["收起顶栏，全屏阅读"].tap()
        } else {
            app.buttons["收起顶栏，全屏阅读"].tap()
        }
        sleep(1)
        shot("06-ai-collapsed")
        XCTAssertTrue(app.buttons["展开顶栏"].waitForExistence(timeout: 5))
        app.buttons["展开顶栏"].tap()
        sleep(1)
        let themeToggle = app.buttons["readerThemeToggle"]
        XCTAssertTrue(themeToggle.waitForExistence(timeout: 5))
        let initialThemeLabel = themeToggle.label
        themeToggle.tap()
        let themeChanged = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label != %@", initialThemeLabel),
            object: themeToggle
        )
        XCTAssertEqual(XCTWaiter.wait(for: [themeChanged], timeout: 5), .completed,
                       "阅读器明暗切换应即时更新")
        shot("07-ai-theme")
        themeToggle.tap()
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
        app.buttons["AI 对照"].firstMatch.tap()
        let cachedTranslation = "在样本内噪声的影响下，相关矩阵的估计通常会受到干扰。"
        XCTAssertTrue(app.staticTexts[cachedTranslation].waitForExistence(timeout: 10), "第 2 页应读取对照翻译缓存")
        XCTAssertTrue(app.staticTexts["缓存样例 · 3 段 · 已缓存"].exists)
        if isCompact {
            XCTAssertTrue(app.staticTexts["The determination of correlation matrices is typically affected by in-sample noise."].exists, "iPhone 应同时显示本段原文")
        }
        sleep(1)
        shot("08d-pdf-translation-cached")
        app.buttons["下一页"].tap()
        XCTAssertTrue(app.staticTexts["第 3 / 6 页"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["本页翻译未完成"].waitForExistence(timeout: 10), "翻页后应同步加载第 3 页")
        sleep(1)
        shot("08e-pdf-translation-page3")
        app.buttons["上一页"].tap()
        XCTAssertTrue(app.staticTexts["第 2 / 6 页"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[cachedTranslation].waitForExistence(timeout: 10), "返回第 2 页应恢复缓存译文")
        app.buttons["PDF 原文"].firstMatch.tap()
        app.buttons["关闭 PDF 阅读"].tap()
        sleep(1)
        app.buttons["关闭阅读页"].tap()
        sleep(1)
    }

    func testReaderRestoresProgress() throws {
        XCTAssertTrue(app.navigationBars["书库"].waitForExistence(timeout: 10))
        tapTab("搜索")
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("correlation")
        sleep(1)
        paperCard("Cleaning Correlation Matrices").tap()
        XCTAssertTrue(app.staticTexts["文献详情"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["AI重排"].exists)
        let read = app.buttons["读重排版"].firstMatch
        XCTAssertTrue(read.waitForExistence(timeout: 5))
        read.tap()
        XCTAssertTrue(app.staticTexts["已缓存 · 零 token"].waitForExistence(timeout: 10))
        sleep(2)

        let figLink = app.links["原文第 5 页 ↗"].firstMatch
        XCTAssertTrue(figLink.waitForExistence(timeout: 5))
        for _ in 0..<6 {
            readerSwipe(up: true)
            usleep(600_000)
        }
        readerSwipe(up: false)
        usleep(700_000)
        XCTAssertTrue(app.buttons["关闭阅读页"].waitForExistence(timeout: 3))
        let savedY = figLink.frame.midY
        app.buttons["关闭阅读页"].tap()
        sleep(1)

        paperCard("Cleaning Correlation Matrices").tap()
        XCTAssertTrue(app.staticTexts["文献详情"].waitForExistence(timeout: 5))
        let reopenedRead = app.buttons["读重排版"].firstMatch
        XCTAssertTrue(reopenedRead.waitForExistence(timeout: 5))
        reopenedRead.tap()
        XCTAssertTrue(app.staticTexts["已缓存 · 零 token"].waitForExistence(timeout: 10))
        sleep(2)
        XCTAssertEqual(figLink.frame.midY, savedY, accuracy: app.frame.height * 0.08,
                       "重新打开应恢复到上次阅读位置")
        app.buttons["关闭阅读页"].tap()
    }

    func testBulkDeleteUndoAndSavedView() throws {
        XCTAssertTrue(app.navigationBars["书库"].waitForExistence(timeout: 10))
        app.buttons["批量选择"].tap()
        sleep(1)
        let bulkCard = paperCard("A Tool Kit for Factor-Mimicking Portfolios")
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
        XCTAssertFalse(app.staticTexts["依次选择体裁、研究主题与标签，匹配的论文会出现在下方。"].exists)
        XCTAssertTrue(app.staticTexts["体裁"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["体例"].exists)
        XCTAssertFalse(app.staticTexts["阅读进度"].exists)
        XCTAssertTrue(app.staticTexts["研究主题"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["标签"].waitForExistence(timeout: 5))
        shot("11-browse-tab")
        filterCard("体裁", "论文").tap()
        sleep(1)
        XCTAssertTrue(app.buttons["查看结果"].waitForExistence(timeout: 5))
        shot("11b-browse-selected")
        let allGenres = filterCard("体裁", "全部")
        XCTAssertTrue(allGenres.waitForExistence(timeout: 5))
        allGenres.tap()
        sleep(1)
        XCTAssertFalse(app.buttons["查看结果"].exists)
        tapTab("书库")
        sleep(1)
        XCTAssertTrue(app.staticTexts["全部文献"].waitForExistence(timeout: 5))
    }

    func testSettingsModelCatalogControls() throws {
        XCTAssertTrue(app.navigationBars["书库"].waitForExistence(timeout: 10))
        tapTab("设置")
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))
        let listMode = app.buttons["从列表选择"].firstMatch
        if listMode.waitForExistence(timeout: 2) {
            listMode.tap()
        }
        let fetch = app.buttons["获取最新模型"].firstMatch
        XCTAssertTrue(fetch.waitForExistence(timeout: 5))
        XCTAssertFalse(fetch.isEnabled)
        let key = app.secureTextFields["API Key"].firstMatch
        XCTAssertTrue(key.waitForExistence(timeout: 5))
        key.tap()
        key.typeText("test-key-not-sent")
        XCTAssertTrue(fetch.isEnabled)
        let manual = app.buttons["手动输入"].firstMatch
        for _ in 0..<8 where !(manual.exists && manual.isHittable) {
            app.swipeDown()
        }
        XCTAssertTrue(manual.waitForExistence(timeout: 5))
        manual.tap()
        let model = app.textFields["模型 ID"].firstMatch
        XCTAssertTrue(model.waitForExistence(timeout: 5))
        sleep(1)
        shot("12-settings-models")
        let zhipu = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "智谱 GLM")).firstMatch
        XCTAssertTrue(zhipu.waitForExistence(timeout: 5))
        zhipu.tap()
        sleep(1)
        XCTAssertTrue(app.buttons["获取最新模型"].firstMatch.exists)
        shot("13-settings-provider")
    }

    func testDarkThemeLibraryAndBrowse() throws {
        XCTAssertTrue(app.navigationBars["书库"].waitForExistence(timeout: 10))
        tapTab("设置")
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))
        let dark = app.buttons["深色"].firstMatch
        XCTAssertTrue(dark.waitForExistence(timeout: 5))
        dark.tap()
        sleep(1)
        tapTab("书库")
        sleep(1)
        shot("14-library-dark")
        tapTab("浏览")
        sleep(1)
        shot("15-browse-dark")
        tapTab("设置")
        app.buttons["跟随系统"].firstMatch.tap()
    }
}