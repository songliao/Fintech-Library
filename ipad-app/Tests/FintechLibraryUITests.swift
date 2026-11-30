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
        let seedURL = testSeed.appendingPathComponent("seed.json")
        var seed = try JSONSerialization.jsonObject(with: Data(contentsOf: seedURL)) as! [String: Any]
        var docs = seed["docs"] as! [String: Any]
        var detailDoc = docs["15299_paper_EQNdH8FY.pdf"] as! [String: Any]
        detailDoc["abstract"] = " \n "
        detailDoc["abstractZh"] = "仅用于验证 AI 中文摘要独立显示的测试摘要。"
        detailDoc["topics"] = [
            "因子模拟组合与风险平价",
            "高维随机矩阵理论及其应用",
            "投资组合构建与稳健优化",
            "资产定价与市场微观结构",
            "机器学习在金融预测中的应用",
            "风险管理与尾部依赖建模",
            "多因子模型与另类数据",
            "动态资产配置策略研究",
        ]
        docs["15299_paper_EQNdH8FY.pdf"] = detailDoc
        seed["docs"] = docs
        try JSONSerialization.data(withJSONObject: seed).write(to: seedURL, options: .atomic)
        let pageCache = testSeed.appendingPathComponent("cache/pages/109-2016-Cleaning-Correlation-Matrices.pdf", isDirectory: true)
        try fm.createDirectory(at: pageCache, withIntermediateDirectories: true)
        try Data(contentsOf: testsDir.appendingPathComponent("Fixtures/p2.json"))
            .write(to: pageCache.appendingPathComponent("p2.json"), options: .atomic)
        let reflowCache = testSeed.appendingPathComponent("cache/translations/109-2016-Cleaning-Correlation-Matrices.pdf", isDirectory: true)
        try fm.createDirectory(at: reflowCache, withIntermediateDirectories: true)
        let reflowFixture = """
        {
          "signature": "2-1795609507802",
          "segments": [
            {"id": 0, "orig": "Cleaning correlation matrices", "trans": "相关矩阵清洗"},
            {"id": 1, "orig": "A new cleaning recipe that outperforms all existing estimators in terms of the out-of-sample risk of synthetic portfolios", "trans": "一种在合成投资组合的样本外风险方面优于现有估计方法的新型清洗方案"},
            {"id": 5, "orig": "Cleaning correlation matrices", "trans": "相关矩阵清洗"},
            {"id": 6, "orig": "The determination of correlation matrices is typically affected by in-sample noise. Joël Bun, Jean-Philippe Bouchaud and Marc Potters propose a simple, yet optimal, estimator of the true underlying correlation matrix and show that this new cleaning recipe outperforms all existing estimators in terms of the out-of-sample risk of synthetic portfolios", "trans": "相关矩阵的测定通常会受到样本内噪声的影响。Joël Bun、Jean-Philippe Bouchaud 和 Marc Potters 提出了一种简单而最优的真实底层相关矩阵估计方法，并表明这种新型清洗方案在合成投资组合的样本外风险方面优于所有现有估计方法。"}
          ],
          "model": "deepseek-flash",
          "createdAt": 1795609508000
        }
        """
        try Data(reflowFixture.utf8).write(to: reflowCache.appendingPathComponent("2-1795609507802.json"), options: .atomic)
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
    private func scrollTo(_ element: XCUIElement, in scrollView: XCUIElement? = nil, maxSwipes: Int = 12) -> Bool {
        if let scrollView {
            guard scrollView.waitForExistence(timeout: 3) else { return false }
            for _ in 0..<3 where !(element.exists && element.isHittable) {
                let start = scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.82))
                let end = scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.18))
                start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0.2)
            }
        } else {
            for _ in 0..<maxSwipes where !(element.exists && element.isHittable) {
                app.swipeUp()
            }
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

    private func openCachedPaper() {
        tapTab("搜索")
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("correlation")
        usleep(700_000)
        paperCard("Cleaning Correlation Matrices").tap()
        XCTAssertTrue(app.staticTexts["文献详情"].waitForExistence(timeout: 5))
    }

    private func openAIReflow() {
        let read = app.buttons["读重排版"].firstMatch
        XCTAssertTrue(read.waitForExistence(timeout: 5))
        read.tap()
        XCTAssertTrue(app.buttons["返回"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 10))
        usleep(1_500_000)
    }

    private func hittableButton(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", label))
            .allElementsBoundByIndex.first { $0.isHittable } ?? app.buttons[label].firstMatch
    }

    private func openReaderSettings() {
        let button = hittableButton("页面设置")
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
        XCTAssertTrue(app.scrollViews["readerSettingsScroll"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["页面设置"].exists, "设置弹窗不再显示标题")
        XCTAssertFalse(app.buttons["关闭页面设置"].exists, "设置弹窗不再有 X 按钮")
    }

    /// 无 X 按钮：靠拖拽指示条下滑关闭弹层
    private func closeReaderSettings() {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.53))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
        start.press(forDuration: 0.05, thenDragTo: end)
        usleep(700_000)
    }

    private func segmentedOption(_ group: String, _ option: String) -> XCUIElement {
        let control = app.segmentedControls[group]
        return control.exists ? control.buttons[option] : app.buttons[option].firstMatch
    }

    private func translationSwitch() -> XCUIElement {
        app.switches.matching(identifier: "AI 翻译").firstMatch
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
        // 书库页不再重复展示 logo 与中英文品牌名，也不再提供阅读状态筛选
        if isCompact {
            XCTAssertFalse(app.images["学术骇客"].exists)
            XCTAssertFalse(app.staticTexts["学术骇客"].exists)
        } else {
            XCTAssertFalse(app.images["学术骇客"].exists)
            XCTAssertEqual(app.staticTexts.matching(identifier: "学术骇客").count, 1)
        }
        XCTAssertFalse(app.staticTexts["SCHOLAR HACKER"].exists)
        XCTAssertFalse(app.buttons["全部"].exists)
        XCTAssertFalse(app.buttons["待读"].exists)
        XCTAssertFalse(app.buttons["阅读中"].exists)
        XCTAssertFalse(app.buttons["已读"].exists)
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
        XCTAssertTrue(app.buttons["AI文献管理员"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["AI重排"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["编辑"].exists)
        XCTAssertTrue(app.buttons["分享 PDF"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["关闭"].exists)
        let firstTopic = app.buttons["研究主题 因子模拟组合与风险平价"]
        let lastTopic = app.buttons["研究主题 动态资产配置策略研究"]
        XCTAssertTrue(firstTopic.waitForExistence(timeout: 5))
        XCTAssertTrue(lastTopic.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(lastTopic.frame.minY, firstTopic.frame.minY + 10, "主题卡片应扩展为多行")
        shot("04-detail")
        let aiAbstract = app.staticTexts["仅用于验证 AI 中文摘要独立显示的测试摘要。"]
        XCTAssertTrue(aiAbstract.waitForExistence(timeout: 5), "只有 AI 中文摘要时仍应显示摘要内容")
        XCTAssertFalse(app.staticTexts["暂无归纳，点「重新归纳」由 AI投研生成主要内容与结论。"].exists)
        XCTAssertTrue(app.staticTexts["AI投研 · 主要内容与结论"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["AI投研重新归纳"].waitForExistence(timeout: 5))
        app.swipeDown()
        sleep(1)
    }

    private func openToolKitDetail() {
        tapTab("搜索")
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("Tool Kit")
        usleep(700_000)
        let card = paperCard("A Tool Kit for Factor-Mimicking Portfolios")
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.tap()
        XCTAssertTrue(app.staticTexts["文献详情"].waitForExistence(timeout: 5))
    }

    /// 详情页的研究主题 chip：点击筛选同主题文献，而不是原地编辑
    func testDetailTopicChipFilters() throws {
        XCTAssertTrue(app.navigationBars["书库"].waitForExistence(timeout: 10))
        openToolKitDetail()
        let topicChip = app.buttons["研究主题 因子模拟组合与风险平价"].firstMatch
        XCTAssertTrue(topicChip.waitForExistence(timeout: 5))
        XCTAssertTrue(topicChip.isHittable)
        topicChip.tap()
        XCTAssertTrue(app.staticTexts["筛选结果"].waitForExistence(timeout: 8), "点击主题应跳到浏览页的筛选结果")
        XCTAssertTrue(app.buttons["清除筛选"].waitForExistence(timeout: 5), "主题应成为筛选条件")
        XCTAssertFalse(app.staticTexts["文献详情"].exists, "筛选后详情弹层应关闭")
        shot("detail-topic-filter")
    }

    /// 详情页的标签 chip：点击进入筛选结果，不再一点就删除标签
    func testDetailTagChipFiltersInsteadOfDelete() throws {
        XCTAssertTrue(app.navigationBars["书库"].waitForExistence(timeout: 10))
        openToolKitDetail()
        let tagChip = app.buttons["标签 FMP"].firstMatch
        XCTAssertTrue(scrollTo(tagChip), "标签 chip 应能滚动到达")
        shot("detail-tags")
        tagChip.tap()
        XCTAssertTrue(app.staticTexts["筛选结果"].waitForExistence(timeout: 8), "点击标签应跳到浏览页的筛选结果")
        XCTAssertTrue(app.buttons["清除筛选"].waitForExistence(timeout: 5), "标签应成为筛选条件")
        shot("detail-tag-filter")
    }

    /// 纸张色 / 字体 / 三档字号确实作用到阅读页（截图留证）
    func testReaderTypographyAndPaperApply() throws {
        XCTAssertTrue(app.navigationBars["书库"].waitForExistence(timeout: 10))
        openCachedPaper()
        openAIReflow()
        shot("09-base")

        openReaderSettings()
        app.buttons["冷灰"].tap()
        XCTAssertTrue(app.buttons["冷灰"].isSelected)
        closeReaderSettings()
        usleep(500_000)
        shot("09-paper-cool")

        openReaderSettings()
        app.buttons["大A"].firstMatch.tap()
        XCTAssertTrue(app.buttons["大A"].firstMatch.isSelected)
        closeReaderSettings()
        usleep(700_000)
        shot("09b-largeA")

        openReaderSettings()
        app.buttons["小A"].firstMatch.tap()
        XCTAssertTrue(app.buttons["小A"].firstMatch.isSelected)
        closeReaderSettings()
        usleep(700_000)
        shot("09c-smallA")

        openReaderSettings()
        let systemFont = app.buttons["系统"].firstMatch
        XCTAssertTrue(systemFont.waitForExistence(timeout: 5), "字体分段控件应可见")
        XCTAssertTrue(systemFont.isSelected)
        let song = app.buttons["宋体"].firstMatch
        XCTAssertTrue(song.waitForExistence(timeout: 5))
        song.tap()
        XCTAssertTrue(song.isSelected)
        shot("09d-font-control")
        closeReaderSettings()
        usleep(700_000)
        shot("09e-songti")
    }

    /// PDF 原文页也能被纸张色染上，且文字仍清晰可读
    func testPDFPaperTint() throws {
        XCTAssertTrue(app.navigationBars["书库"].waitForExistence(timeout: 10))
        openCachedPaper()
        app.buttons["阅读 PDF"].tap()
        XCTAssertTrue(app.staticTexts["第 1 / 6 页"].waitForExistence(timeout: 8))
        shot("10-pdf-default")
        openReaderSettings()
        app.buttons["冷灰"].tap()
        XCTAssertTrue(app.buttons["冷灰"].isSelected)
        closeReaderSettings()
        usleep(600_000)
        shot("10b-pdf-cool")
    }

    func testCachedReaderSettingsAndTranslation() throws {
        XCTAssertTrue(app.navigationBars["书库"].waitForExistence(timeout: 10))
        openCachedPaper()
        openAIReflow()
        shot("05-reader-glass")

        let chrome = app.buttons.matching(NSPredicate(format: "label IN %@", ["返回", "页面设置"]))
        XCTAssertEqual(chrome.count, 2, "阅读顶栏只保留返回和页面设置")
        XCTAssertFalse(app.buttons["展开顶栏"].exists)
        XCTAssertFalse(app.buttons["关闭阅读页"].exists)
        XCTAssertFalse(app.buttons["PDF 原文"].exists)
        XCTAssertFalse(app.buttons["readerThemeToggle"].exists)

        openReaderSettings()
        XCTAssertFalse(app.staticTexts["100%"].exists, "字号不再用百分比表示")
        XCTAssertFalse(app.buttons["放大字号"].exists)
        XCTAssertFalse(app.buttons["缩小字号"].exists)
        let small = app.buttons["小A"].firstMatch
        let medium = app.buttons["中A"].firstMatch
        let large = app.buttons["大A"].firstMatch
        XCTAssertTrue(medium.waitForExistence(timeout: 5))
        XCTAssertTrue(medium.isSelected, "默认选中中A")
        large.tap()
        XCTAssertTrue(large.isSelected)
        small.tap()
        XCTAssertTrue(small.isSelected)
        medium.tap()
        XCTAssertTrue(medium.isSelected)

        let comfortable = segmentedOption("页面宽度", "舒适")
        let wide = segmentedOption("页面宽度", "宽屏")
        XCTAssertTrue(comfortable.waitForExistence(timeout: 3))
        XCTAssertTrue(wide.waitForExistence(timeout: 3))
        comfortable.tap()
        XCTAssertTrue(comfortable.isSelected)
        wide.tap()
        XCTAssertTrue(wide.isSelected)

        app.buttons["纯白"].tap()
        XCTAssertTrue(app.buttons["纯白"].isSelected)
        app.buttons["冷灰"].tap()
        XCTAssertTrue(app.buttons["冷灰"].isSelected)
        app.buttons["雾白"].tap()
        XCTAssertTrue(app.buttons["雾白"].isSelected)

        let dark = segmentedOption("外观", "深色")
        let light = segmentedOption("外观", "浅色")
        dark.tap()
        XCTAssertTrue(dark.isSelected)
        light.tap()
        XCTAssertTrue(light.isSelected)
        segmentedOption("外观", "跟随系统").tap()

        let translation = translationSwitch()
        XCTAssertTrue(translation.waitForExistence(timeout: 5))
        translation.tap()
        XCTAssertTrue(app.staticTexts["已缓存 · 零 token"].exists)
        shot("06-reader-settings")
        closeReaderSettings()

        let cachedReflowTranslation = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "样本内噪声")).firstMatch
        XCTAssertTrue(cachedReflowTranslation.waitForExistence(timeout: 10), "AI 重排应注入缓存译文")
        shot("07-reflow-translation-cached")

        openReaderSettings()
        translationSwitch().tap()
        closeReaderSettings()
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: cachedReflowTranslation)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 8), .completed, "关闭翻译应恢复纯原文")

        app.swipeUp()
        usleep(900_000)
        XCTAssertTrue(app.buttons["返回"].firstMatch.waitForExistence(timeout: 3), "滚动后返回按钮仍常驻")
        XCTAssertTrue(app.buttons["返回"].firstMatch.isHittable, "顶栏不再随滚动隐藏")
        XCTAssertTrue(app.buttons["页面设置"].firstMatch.waitForExistence(timeout: 3), "滚动后设置按钮仍常驻")
        openReaderSettings()
        let readPDF = app.buttons["阅读 PDF 原文"]
        XCTAssertTrue(scrollTo(readPDF, in: app.scrollViews["readerSettingsScroll"]), "页面设置中的 PDF 操作应滚动可达")
        readPDF.tap()
        XCTAssertTrue(app.buttons["返回"].firstMatch.waitForExistence(timeout: 8), "应打开 PDF 阅读器")
        XCTAssertTrue(app.staticTexts["第 1 / 6 页"].waitForExistence(timeout: 5))
        hittableButton("返回").tap()
        XCTAssertTrue(app.staticTexts["文献详情"].waitForExistence(timeout: 8), "PDF 返回应回到文献详情")
    }

    /// 回归：AI 重排里开启翻译后，点「阅读 PDF 原文」不应继承翻译状态
    func testOriginalPDFDoesNotInheritReflowTranslation() throws {
        XCTAssertTrue(app.navigationBars["书库"].waitForExistence(timeout: 10))
        openCachedPaper()
        openAIReflow()
        openReaderSettings()
        translationSwitch().tap()
        closeReaderSettings()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "样本内噪声")).firstMatch
            .waitForExistence(timeout: 10), "AI 重排翻译已开启")

        openReaderSettings()
        let readPDF = app.buttons["阅读 PDF 原文"]
        XCTAssertTrue(scrollTo(readPDF, in: app.scrollViews["readerSettingsScroll"]), "PDF 原文入口应滚动可达")
        readPDF.tap()
        XCTAssertTrue(app.staticTexts["第 1 / 6 页"].waitForExistence(timeout: 8))
        openReaderSettings()
        XCTAssertEqual(translationSwitch().value as? String, "0", "PDF 原文不应继承 AI 重排的翻译开关")
        closeReaderSettings()
        hittableButton("返回").tap()
        XCTAssertTrue(app.staticTexts["文献详情"].waitForExistence(timeout: 8))
    }

    func testPDFReaderSettingsAndCachedTranslation() throws {
        XCTAssertTrue(app.navigationBars["书库"].waitForExistence(timeout: 10))
        openCachedPaper()
        app.buttons["阅读 PDF"].tap()
        XCTAssertTrue(app.buttons["返回"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["第 1 / 6 页"].waitForExistence(timeout: 8))

        app.buttons["下一页"].tap()
        XCTAssertTrue(app.staticTexts["第 2 / 6 页"].waitForExistence(timeout: 5))
        app.buttons["下一页"].tap()
        XCTAssertTrue(app.staticTexts["第 3 / 6 页"].waitForExistence(timeout: 5))
        shot("08-pdf-page3")
        app.buttons["缩略图 第 5 页"].tap()
        XCTAssertTrue(app.staticTexts["第 5 / 6 页"].waitForExistence(timeout: 5))
        shot("08b-pdf-thumb5")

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
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
            usleep(700_000)
            app.buttons["跳转"].tap()
        }
        XCTAssertTrue(app.staticTexts["第 2 / 6 页"].waitForExistence(timeout: 5))

        openReaderSettings()
        let translation = translationSwitch()
        XCTAssertTrue(translation.waitForExistence(timeout: 5))
        translation.tap()
        closeReaderSettings()
        let cachedTranslation = "在样本内噪声的影响下，相关矩阵的估计通常会受到干扰。"
        XCTAssertTrue(app.staticTexts[cachedTranslation].waitForExistence(timeout: 10), "第 2 页应读取对照翻译缓存")
        XCTAssertTrue(app.staticTexts["缓存样例 · 3 段 · 已缓存"].exists)
        if isCompact {
            XCTAssertTrue(app.staticTexts["The determination of correlation matrices is typically affected by in-sample noise."].exists, "iPhone 应同时显示本段原文")
        }
        shot("08c-pdf-translation-cached")

        app.buttons["下一页"].tap()
        XCTAssertTrue(app.staticTexts["第 3 / 6 页"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["本页翻译未完成"].waitForExistence(timeout: 10), "无网络测试中未缓存页应显示失败状态")
        shot("08d-pdf-translation-page3")
        app.buttons["上一页"].tap()
        XCTAssertTrue(app.staticTexts["第 2 / 6 页"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[cachedTranslation].waitForExistence(timeout: 10), "返回第 2 页应恢复缓存译文")

        openReaderSettings()
        translationSwitch().tap()
        closeReaderSettings()
        XCTAssertTrue(app.otherElements["PDF 原文阅读区"].firstMatch.waitForExistence(timeout: 5),
                      "关闭翻译应恢复 PDF 原文")
        hittableButton("返回").tap()
        XCTAssertTrue(app.staticTexts["文献详情"].waitForExistence(timeout: 8))
    }

    func testReaderRestoresProgress() throws {
        XCTAssertTrue(app.navigationBars["书库"].waitForExistence(timeout: 10))
        openCachedPaper()
        openAIReflow()

        let figLink = app.links["原文第 5 页 ↗"].firstMatch
        XCTAssertTrue(figLink.waitForExistence(timeout: 5))
        for _ in 0..<6 {
            readerSwipe(up: true)
            usleep(600_000)
        }
        readerSwipe(up: false)
        usleep(700_000)
        let savedY = figLink.frame.midY
        hittableButton("返回").tap()
        XCTAssertTrue(app.staticTexts["文献详情"].waitForExistence(timeout: 8))

        let reopenedRead = app.buttons["读重排版"].firstMatch
        XCTAssertTrue(reopenedRead.waitForExistence(timeout: 5))
        reopenedRead.tap()
        XCTAssertTrue(app.buttons["返回"].firstMatch.waitForExistence(timeout: 10))
        usleep(2_000_000)
        XCTAssertTrue(figLink.waitForExistence(timeout: 5))
        XCTAssertEqual(figLink.frame.midY, savedY, accuracy: app.frame.height * 0.08,
                       "重新打开应恢复到上次阅读位置")
        hittableButton("返回").tap()
        XCTAssertTrue(app.staticTexts["文献详情"].waitForExistence(timeout: 8))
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

    func testAboutSheetShowsBrandAndSlogan() throws {
        XCTAssertTrue(app.navigationBars["书库"].waitForExistence(timeout: 10))
        tapTab("设置")
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))
        let about = app.buttons["关于"].firstMatch
        // iPhone 上「关于」在 Form 末尾，屏外 cell 不在可达层级里，先滚到可见
        if !(about.exists && about.isHittable) {
            XCTAssertTrue(scrollTo(about), "关于入口应可点")
        }
        about.tap()
        XCTAssertTrue(app.staticTexts["Scholar Hacker"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Scholar Hacker · 量化金融文献库"].exists)
        XCTAssertTrue(app.staticTexts["For My Perpetual and Resonant Love"].waitForExistence(timeout: 5))
        let version = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "版本 ")).firstMatch
        XCTAssertTrue(version.waitForExistence(timeout: 5))
        XCTAssertFalse(version.label.contains("("), "版本号不带 build 号")
        shot("16-about")
    }

    func testSettingsModelCatalogControls() throws {
        XCTAssertTrue(app.navigationBars["书库"].waitForExistence(timeout: 10))
        tapTab("设置")
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["AI 三个层次"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["AI文献管理员"].exists)
        XCTAssertTrue(app.staticTexts["AI投研"].exists)
        XCTAssertTrue(app.staticTexts["AI翻译"].exists)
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

    private func makeIncomingPDF() throws -> URL {
        let fm = FileManager.default
        let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let seedPDF = testsDir.deletingLastPathComponent()
            .appendingPathComponent("Seed/pdfs/1502.06736v2.pdf")
        let incoming = fm.temporaryDirectory
            .appendingPathComponent("OpenIn-\(UUID().uuidString).pdf")
        try fm.copyItem(at: seedPDF, to: incoming)
        addTeardownBlock { try? fm.removeItem(at: incoming) }
        return incoming
    }

    /// 其他 App 选「用…打开」把 PDF 交给本 App：冷启动时自动导入并打开原文
    func testOpenInFromOtherAppImportsAndOpensPDF() throws {
        let incoming = try makeIncomingPDF()
        // DEBUG 下用环境变量模拟系统投递的文件 URL
        app.terminate()
        app.launchEnvironment["FLIB_OPEN_IN_PDF"] = incoming.path
        app.launch()

        XCTAssertTrue(app.otherElements["PDF 原文阅读区"].firstMatch.waitForExistence(timeout: 15),
                      "Open in 投递的 PDF 应导入后自动打开原文阅读器")
        shot("16-open-in-reader")
        app.buttons["返回"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["书库"].waitForExistence(timeout: 8),
                      "关闭阅读器应回到书库")
    }

    /// App 已在运行时收到「用…打开」投递的 PDF，同样自动导入并打开原文
    func testOpenInWhileRunningImportsAndOpensPDF() throws {
        let incoming = try makeIncomingPDF()
        app.terminate()
        app.launchEnvironment["FLIB_OPEN_IN_PDF"] = incoming.path
        app.launchEnvironment["FLIB_OPEN_IN_DELAY"] = "2"
        app.launch()

        XCTAssertTrue(app.navigationBars["书库"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.otherElements["PDF 原文阅读区"].firstMatch.waitForExistence(timeout: 15),
                      "运行中收到 Open in 投递也应自动打开原文阅读器")
    }

    /// 从公众号 / 网页链接导入：抓取正文 → 文字版 PDF 归档 → 离线阅读缓存 → 文献详情
    func testImportFromWebLink() throws {
        let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let fixture = testsDir.appendingPathComponent("Fixtures/wechat-article.html")
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.path))

        app.terminate()
        app.launchEnvironment["FLIB_WEB_IMPORT_FIXTURE"] = fixture.path
        app.launch()

        XCTAssertTrue(app.navigationBars["书库"].waitForExistence(timeout: 10))
        app.buttons["添加文献"].firstMatch.tap()
        let addLink = app.buttons["从网页链接导入"].firstMatch
        XCTAssertTrue(addLink.waitForExistence(timeout: 5))
        addLink.tap()
        XCTAssertTrue(app.navigationBars["从链接导入"].waitForExistence(timeout: 5))

        let title = "雪球期权定价与波动率曲面：一个实证检验"
        XCTAssertTrue(app.staticTexts[title].firstMatch.waitForExistence(timeout: 15),
                      "应解析出公众号文章标题与正文预览")
        shot("17-add-link-preview")
        app.buttons["保存到书库"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["文献详情"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts[title].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["阅读正文"].exists, "网页文献应可直接阅读离线正文")
        XCTAssertTrue(app.buttons["打开原文"].exists || app.links["打开原文"].exists,
                      "详情页应保留原文链接")
        shot("17-web-import-detail")

        app.buttons["阅读 PDF"].firstMatch.tap()
        XCTAssertTrue(app.otherElements["PDF 原文阅读区"].firstMatch.waitForExistence(timeout: 10),
                      "文字版 PDF 归档应能被 PDFKit 打开")
        shot("17-web-import-pdf")

        app.buttons["返回"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["文献详情"].waitForExistence(timeout: 8))
        app.buttons["阅读正文"].firstMatch.tap()
        XCTAssertTrue(app.buttons["返回"].firstMatch.waitForExistence(timeout: 10),
                      "离线正文应能在阅读器中打开")
        sleep(2)
        shot("17-web-import-reader")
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