import XCTest
import UIKit

/// T-Q2 / T-Q3：用原型同款示例数据逐屏截图，附件名 = design/v3/site/baseline/m0 里的同名基线。
/// 导出后用 design/v3/tests/compare-baseline.py 并排对比。
final class V3BaselineUITests: AtlasUITestCase {
    private func openSession(_ title: String) {
        tap("历史")
        tapContaining(title)
    }

    // MARK: iPad 横屏

    func testPadLandscapeLight() throws {
        guard !isPhone else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        try launch()
        XCTAssertTrue(any("研究工作台").waitForExistence(timeout: 10))
        shot("atlas-ipad-light", settle: 2)
        tapContaining("文献，Empirical Asset Pricing")
        shot("ix-atlas-ipad-node-gkx20")
        // G-35：长按文献节点
        app.buttons.matching(NSPredicate(format: "label CONTAINS '文献，Honey'")).firstMatch.press(forDuration: 1.5)
        XCTAssertTrue(button("文献详情").waitForExistence(timeout: 3))
        shot("ix-atlas-ipad-detail-menu")
        dismissPopover()
        tapContaining("文献，Common Risk Factors")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '随机矩阵与协方差清洗'")).firstMatch.tap()
        shot("ix-atlas-ipad-topic-focus")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '随机矩阵与协方差清洗'")).firstMatch.tap()
        for (label, name) in [("引用", "cite"), ("同方法", "method"), ("我的笔记", "notes")] {
            tap(label)
            shot("ix-atlas-ipad-rel-\(name)")
        }
        tap("全部关系")
        tap("待整理")
        shot("ix-atlas-ipad-inbox")
        tap("换主题…")
        shot("ix-atlas-ipad-change-topic")
        dismissPopover()
        if !any("新导入的文献已由").exists { tap("待整理") }
        tap("稍后")
        XCTAssertTrue(any("已移到「稍后再看」").waitForExistence(timeout: 3))
        XCTAssertTrue(any("稍后再看 · 1").exists)
        shot("ix-atlas-ipad-later")
        tap("移回")
        tap("关闭待整理")
        tap("导入")
        shot("ix-atlas-ipad-import")
        tap("从链接导入")
        shot("ix-atlas-ipad-linkimport")
        tap("取消")
        tap("搜索")
        let field = app.textFields["搜索文献、概念、摘录"]
        field.typeText("协方差")
        XCTAssertTrue(any("“协方差” 的搜索结果").waitForExistence(timeout: 5))
        shot("ix-atlas-ipad-search", settle: 1.5)
        shot("library-ipad-light", settle: 0)
    }

    func testPadSettings() throws {
        guard !isPhone else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        try launch(extra: UsageArgument.make())
        tap("设置")
        XCTAssertTrue(any("AI 用量 · 本月（千 tokens）").waitForExistence(timeout: 5))
        XCTAssertTrue(any("155.7").exists, "合计 = 6 类之和（含重排与翻译）")
        shot("ix-atlas-ipad-settings")
        // 4.1 / G-05 不该出现
        XCTAssertFalse(any("AI 三个层次").exists)
        settingsSubpages(prefix: "ix-atlas-ipad-settings", manual: false)
        tap("完成")
        XCTAssertFalse(any("同步与存储").waitForExistence(timeout: 1))
    }

    /// G-37：API Key 与模型两页，及返回首层
    private func settingsSubpages(prefix: String, manual: Bool) {
        tapContaining("API Key")
        let field = app.secureTextFields["api-key-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        XCTAssertFalse(button("保存").isEnabled, "没有改动时不能保存")
        field.tap()
        field.typeText("sk-demo-0000000000003f2a")
        XCTAssertTrue(button("保存").isEnabled)
        shot(prefix + "-key")
        tap("返回")
        XCTAssertTrue(any("AI 用量 · 本月（千 tokens）").waitForExistence(timeout: 3), "返回首层")
        tapContaining("模型")
        XCTAssertTrue(any("获取最新模型").waitForExistence(timeout: 3))
        if manual {
            tap("手动输入")
            XCTAssertTrue(app.textFields["模型 ID"].waitForExistence(timeout: 3))
        }
        shot(prefix + "-model")
        tapContaining("deepseek-chat")
        tap("返回")
        XCTAssertTrue(any("deepseek-chat").waitForExistence(timeout: 3))
    }

    func testPhoneSettings() throws {
        guard isPhone else { throw XCTSkip("iPhone only") }
        try launch(AtlasSeed(pending: Self.phoneQueue), extra: UsageArgument.make())
        tap("书库")
        tap("设置")
        XCTAssertTrue(any("重排与翻译").waitForExistence(timeout: 5))
        shot("ix-library-iphone-settings")
        settingsSubpages(prefix: "ix-library-iphone-settings", manual: true)
        tap("完成")
    }

    func testPadMatrix() throws {
        guard !isPhone else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        try launch(AtlasSeed(matrixRows: true))
        openMatrix()
        shot("matrix-ipad-light")
        tapContaining("树状聚类")
        shot("ix-matrix-ipad-cell")
        dismissPopover()
        tap("导出")
        shot("ix-matrix-ipad-export")
        dismissPopover()
        tap("添加维度")
        tap("样本区间")
        shot("ix-matrix-ipad-adddim")
        tap("添加")
        shot("ix-matrix-ipad-newcol", settle: 2)
    }

    private func openMatrix() {
        tap("文献矩阵")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", AtlasSeed.riskParity)).firstMatch.tap()
        XCTAssertTrue(any("树状聚类").waitForExistence(timeout: 5))
    }

    func testPadAsk() throws {
        guard !isPhone else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        try launch()
        tap("问书库")
        openSession("协方差矩阵的估计误差")
        shot("ask-ipad-light", settle: 1.5)
        app.links.matching(NSPredicate(format: "label CONTAINS '3'")).firstMatch.tap()
        XCTAssertTrue(any("来源 3 · 第 37 页").waitForExistence(timeout: 3))
        shot("ix-ask-ipad-cite3")
        tap("提问范围")
        shot("ix-ask-ipad-scope")
        dismissPopover()
        tap("历史")
        shot("ix-ask-ipad-history")
    }

    func testPadReader() throws {
        guard !isPhone else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        try launch()
        tap("读写分屏")
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 10))
        shot("reader-ipad-light", settle: 3)
        let para = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS 'SMB (small minus big)'")).firstMatch
        XCTAssertTrue(para.waitForExistence(timeout: 5))
        para.press(forDuration: 1.0)
        tap("收进知识卡")
        XCTAssertTrue(any("已生成知识卡（原句 + AI 解读 + 页码）").waitForExistence(timeout: 3))
        XCTAssertFalse(button("撤销").exists, "iPad 收集提示不带撤销（原型）")
        shot("ix-reader-ipad-captured")
        tap("新建知识卡")
        shot("ix-reader-ipad-noteadd")
        dismissPopover(0.3, 0.5)
        tap("切换主题笔记")
        shot("ix-reader-ipad-switch-topic")
        dismissPopover(0.3, 0.5)
        tap("对照")
        shot("ix-reader-ipad-dual", settle: 2.5)
        tap("重排")
        any("问题：").tap()
        XCTAssertTrue(any("编辑知识卡").waitForExistence(timeout: 3))
        shot("ix-reader-ipad-card-editor")
    }

    // MARK: 深色 / 竖屏

    func testPadDark() throws { try padTour(portrait: false, dark: true) }
    func testPadPortraitLight() throws { try padTour(portrait: true, dark: false) }
    func testPadPortraitDark() throws { try padTour(portrait: true, dark: true) }

    private func padTour(portrait: Bool, dark: Bool) throws {
        guard !isPhone else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = portrait ? .portrait : .landscapeLeft
        try launch(AtlasSeed(matrixRows: true), dark: dark)
        let d = portrait ? "ipadp" : "ipad", m = dark ? "dark" : "light"
        func side() { if portrait { tap("显示侧栏") } }
        shot("atlas-\(d)-\(m)", settle: 2.5)
        side()
        if portrait && !dark { shot("ix-atlas-ipadp-sidebar") }
        tap("文献矩阵")
        side()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", AtlasSeed.riskParity)).firstMatch.tap()
        XCTAssertTrue(any("树状聚类").waitForExistence(timeout: 5))
        shot("matrix-\(d)-\(m)")
        side()
        tap("问书库")
        openSession("协方差矩阵的估计误差")
        shot("ask-\(d)-\(m)", settle: 1.5)
        side()
        app.textFields["搜索文献、概念、摘录"].tap()
        app.textFields["搜索文献、概念、摘录"].typeText("协方差")
        XCTAssertTrue(any("“协方差” 的搜索结果").waitForExistence(timeout: 5))
        if portrait { dismissPopover(0.9, 0.95) }
        shot("library-\(d)-\(m)", settle: 1.5)
        tap("关闭搜索")
        if portrait { if !button("读写分屏").exists { side() } }
        tap("读写分屏")
        shot("reader-\(d)-\(m)", settle: 4)
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    // MARK: 状态（G-27 / G-30 / G-32 / T-X8）

    func testPadStates() throws {
        guard !isPhone else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        for (state, ai) in [("loading", "slow"), ("error", "fail"), ("nokey", nil)] as [(String, String?)] {
            try launch(AtlasSeed(matrixRows: true, stripSuggestions: true), ai: ai)
            tap("待整理")
            shot("state-\(state)-atlas-ipad", settle: 2)
            openMatrix()
            if state != "nokey" {
                tap("添加维度")
                tap("样本区间")
                tap("添加")
            }
            shot("state-\(state)-matrix-ipad", settle: 1.5)
            tap("问书库")
            if state == "nokey" {
                openSession("协方差矩阵的估计误差")
            } else {
                let f = app.textFields["问你的书库…"]
                f.tap()
                f.typeText("covariance\n")
            }
            shot("state-\(state)-ask-ipad", settle: 2)
            tap("读写分屏")
            let para = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS 'SMB (small minus big)'")).firstMatch
            XCTAssertTrue(para.waitForExistence(timeout: 10))
            para.press(forDuration: 1.0)
            tap("收进知识卡")
            shot("state-\(state)-reader-ipad", settle: 1.5)
        }
        // 离线：横幅 + 输入栏不可用，已有内容照常显示
        try launch(AtlasSeed(matrixRows: true), offline: true)
        XCTAssertTrue(any("离线 · 已缓存的内容可以正常查看，AI 功能暂不可用").waitForExistence(timeout: 8))
        shot("state-offline-atlas-ipad", settle: 2)
        openMatrix()
        shot("state-offline-matrix-ipad")
        tap("问书库")
        openSession("协方差矩阵的估计误差")
        XCTAssertTrue(any("离线时无法提问，已有对话可以正常查看").exists)
        XCTAssertFalse(app.textFields["问你的书库…"].exists)
        shot("state-offline-ask-ipad")
        tap("读写分屏")
        shot("state-offline-reader-ipad", settle: 3)
    }

    func testPadEmpty() throws {
        guard !isPhone else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        try launch(nil)
        XCTAssertTrue(any("从第一篇文献开始").waitForExistence(timeout: 8))
        shot("state-empty-atlas-ipad")
        tap("文献矩阵")
        XCTAssertTrue(any("这个主题还没有文献").waitForExistence(timeout: 3))
        shot("state-empty-matrix-ipad")
        tap("问书库")
        shot("state-empty-ask-ipad")
        tap("读写分屏")
        shot("state-empty-reader-ipad")
    }

    // MARK: iPhone

    private static let phoneQueue = ["lp16", "mrt10", "hlz16"]

    func testPhoneLight() throws { try phoneTour(dark: false) }
    func testPhoneDark() throws { try phoneTour(dark: true) }

    private func phoneTour(dark: Bool) throws {
        guard isPhone else { throw XCTSkip("iPhone only") }
        let m = dark ? "dark" : "light"
        try launch(AtlasSeed(pending: Self.phoneQueue, matrixRows: true), dark: dark)
        XCTAssertTrue(any("AI 已编目 · 待你确认").waitForExistence(timeout: 10))
        shot("atlas-iphone-\(m)", settle: 2)
        tap("比较")
        tap("比较哪个主题")
        if !dark { shot("ix-matrix-iphone-topic") }
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", AtlasSeed.riskParity)).firstMatch.tap()
        XCTAssertTrue(any("树状聚类").waitForExistence(timeout: 5))
        shot("matrix-iphone-\(m)")
        tap("书库")
        shot("library-iphone-\(m)")
        if !dark {
            app.buttons.matching(NSPredicate(format: "label CONTAINS '随机矩阵与协方差清洗'")).firstMatch.tap()
            shot("ix-library-iphone-topic")
            app.buttons.matching(identifier: "topic-chip-all").firstMatch.tap()
            let f = app.textFields["搜索文献、概念、摘录"]
            f.tap()
            f.typeText("协方差")
            shot("ix-library-iphone-search", settle: 1.5)
            tap("取消")
        }
        tapContaining("Common Risk Factors")
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 10))
        shot("reader-iphone-\(m)", settle: 3)
        if !dark {
            let para = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS 'To mimic the risk'")).firstMatch
            para.tap()
            XCTAssertTrue(button("撤销").waitForExistence(timeout: 3))
            shot("ix-reader-iphone-captured")
            tap("高亮")
            sleep(6)
            app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS 'SMB (small minus big)'")).firstMatch.tap()
            shot("ix-reader-iphone-highlight")
        }
        tap("返回")
        tap("问书库")
        tap("更多")
        if !dark { shot("ix-ask-iphone-more") }
        tap("历史对话")
        tapContaining("协方差估计误差对风险平价影响")
        shot("ask-iphone-\(m)", settle: 1.5)
        if !dark {
            tapContaining("引用 2，Maillard")
            XCTAssertTrue(button("打开原文第 6 页").waitForExistence(timeout: 3))
            shot("ix-ask-iphone-sheet")
        }
    }

    func testPhoneTriage() throws {
        guard isPhone else { throw XCTSkip("iPhone only") }
        try launch(AtlasSeed(pending: Self.phoneQueue))
        tapContaining("建议归入")
        shot("ix-atlas-iphone-change-topic")
        dismissPopover(0.5, 0.95)
        tap("知识地图")
        shot("ix-atlas-iphone-map", settle: 1.5)
        tap("返回")
        tap("接受")
        sleep(1)
        tap("稍后")
        sleep(1)
        tap("接受")
        XCTAssertTrue(any("收件箱清空").waitForExistence(timeout: 4))
        XCTAssertTrue(any("2 篇文献已归入主题，知识地图已更新").exists)
        XCTAssertFalse(any("再演示一次").exists)
        shot("ix-atlas-iphone-done", settle: 4)
    }

    func testPhoneStates() throws {
        guard isPhone else { throw XCTSkip("iPhone only") }
        for (state, ai) in [("loading", "slow"), ("error", "fail"), ("nokey", nil)] as [(String, String?)] {
            try launch(AtlasSeed(pending: Self.phoneQueue, matrixRows: true, stripSuggestions: true), ai: ai)
            shot("state-\(state)-atlas-iphone", settle: 3)
            tap("书库")
            shot("state-\(state)-library-iphone")
            tapContaining("Common Risk Factors")
            let para = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS 'To mimic the risk'")).firstMatch
            XCTAssertTrue(para.waitForExistence(timeout: 10))
            para.tap()
            shot("state-\(state)-reader-iphone", settle: 1.5)
            tap("返回")
            tap("问书库")
            if state == "nokey" {
                tap("更多")
                tap("历史对话")
                tapContaining("协方差估计误差对风险平价影响")
            } else {
                let f = app.textFields["继续追问…"]
                f.tap()
                f.typeText("covariance\n")
            }
            shot("state-\(state)-ask-iphone", settle: 2)
        }
        try launch(AtlasSeed(pending: Self.phoneQueue, matrixRows: true), offline: true)
        XCTAssertTrue(any("离线 · 已缓存的内容可以正常查看，AI 功能暂不可用").waitForExistence(timeout: 8))
        shot("state-offline-atlas-iphone", settle: 2)
        tap("比较")
        shot("state-offline-matrix-iphone")
        tap("书库")
        shot("state-offline-library-iphone")
        tapContaining("Common Risk Factors")
        shot("state-offline-reader-iphone", settle: 3)
        tap("返回")
        tap("问书库")
        tap("更多")
        tap("历史对话")
        tapContaining("协方差估计误差对风险平价影响")
        XCTAssertTrue(any("离线时无法提问").exists)
        shot("state-offline-ask-iphone")
    }

    func testPhoneEmpty() throws {
        guard isPhone else { throw XCTSkip("iPhone only") }
        try launch(nil)
        XCTAssertTrue(any("还没有文献").waitForExistence(timeout: 8))
        shot("state-empty-atlas-iphone")
        tap("比较")
        shot("state-empty-matrix-iphone")
        tap("书库")
        shot("state-empty-library-iphone")
        tap("问书库")
        shot("state-empty-ask-iphone")
    }
}

/// 用启动参数写入本月用量（UserDefaults 参数域），与原型数值一致
enum UsageArgument {
    static func make() -> [String] {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: Date())
        let month = String(format: "%04d-%02d", c.year!, c.month!)
        let json = "{\"\(month)\":{\"catalog\":18200,\"citation\":6100,\"card\":3400,\"matrix\":22800,\"ask\":41500,\"reader\":63700}}"
        return ["-aiUsage.v1", "<" + Data(json.utf8).map { String(format: "%02x", $0) }.joined() + ">"]
    }
}
