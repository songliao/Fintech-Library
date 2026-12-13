import XCTest
import UIKit

/// M1 新骨架（T-U1 / T-U12 / G-01…G-07 / G-32）的冒烟测试 + 截图（附件保存在 xcresult，用于与基线对照）。
/// 种子目录由运行环境 TEST_RUNNER_FLIB_SEED_DIR 传入（文献不入库）；没有时跳过。
final class V3ShellUITests: XCTestCase {
    var app: XCUIApplication!
    private var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    private func launch(empty: Bool = false, dark: Bool = false) throws {
        continueAfterFailure = false
        app = XCUIApplication()
        let env = ProcessInfo.processInfo.environment
        if empty {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("v3-empty-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            app.launchEnvironment["FLIB_SEED_DIR"] = dir.path
        } else {
            guard let seed = env["FLIB_SEED_DIR"], !seed.isEmpty else { throw XCTSkip("需要 FLIB_SEED_DIR 种子目录") }
            app.launchEnvironment["FLIB_SEED_DIR"] = seed
        }
        app.launchEnvironment["FLIB_UI_TEST"] = "1"
        app.launchArguments += ["-resetStore", "-appTheme", dark ? "dark" : "light"]
        app.launch()
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func tap(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let el = app.buttons[label].firstMatch
        XCTAssertTrue(el.waitForExistence(timeout: 5), "找不到按钮：\(label)", file: file, line: line)
        el.tap()
    }

    // MARK: iPad

    func testPadLandscapeShell() throws {
        guard !isPhone else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        try launch()
        XCTAssertTrue(app.staticTexts["研究工作台"].waitForExistence(timeout: 8))
        for old in ["浏览", "书库"] {
            XCTAssertFalse(app.buttons[old].exists, "旧导航不应出现：\(old)")
        }
        XCTAssertFalse(app.navigationBars.firstMatch.exists, "iPad 不显示系统导航栏")
        sleep(1)
        shot("ipad-atlas")

        tap("待整理")
        XCTAssertTrue(app.staticTexts["新导入的文献已由 AI 文献管理员编目，确认归档位置即可。"].waitForExistence(timeout: 3))
        shot("ipad-inbox")
        tap("关闭待整理")

        for s in ["文献矩阵", "问书库"] {
            tap(s)
            sleep(1)
            shot("ipad-\(s)")
        }
        tap("读写分屏")
        XCTAssertFalse(app.staticTexts["研究工作台"].exists, "读写分屏不显示侧栏")
        shot("ipad-读写分屏")
        tap("返回")
        XCTAssertTrue(app.staticTexts["研究工作台"].waitForExistence(timeout: 3))

        // G-06 导入菜单
        tap("导入")
        XCTAssertTrue(app.buttons["导入 PDF"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["从链接导入"].exists)
        shot("ipad-import")
        app.buttons["从链接导入"].tap()
        XCTAssertTrue(app.staticTexts["会离线保存标题、作者、发布时间、正文与图片，并进入「待整理」。"].waitForExistence(timeout: 3))
        shot("ipad-linkimport")
        app.buttons["取消"].firstMatch.tap()

        // G-05 设置
        tap("设置")
        sleep(1)
        shot("ipad-settings")
        app.buttons["完成"].firstMatch.tap()

        // G-07 侧栏搜索 → 结果面板 → 打开详情（现有功能）
        let field = app.textFields["搜索文献、概念、摘录"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText("learning")
        let header = app.staticTexts["“learning” 的搜索结果"]
        XCTAssertTrue(header.waitForExistence(timeout: 5))
        sleep(2)
        shot("ipad-search")
    }

    func testPadPortraitSidebarCollapses() throws {
        guard !isPhone else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .portrait
        try launch()
        tap("显示侧栏")
        XCTAssertTrue(app.staticTexts["研究工作台"].waitForExistence(timeout: 3))
        shot("ipadp-sidebar")
        tap("收起侧栏")
        XCTAssertFalse(app.staticTexts["研究工作台"].waitForExistence(timeout: 1))
        shot("ipadp-atlas")
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func testPadEmptyStates() throws {
        guard !isPhone else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        try launch(empty: true)
        XCTAssertTrue(app.staticTexts["从第一篇文献开始"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["0 篇 · 0 个主题 · 0 张知识卡"].exists)
        XCTAssertTrue(app.staticTexts["还没有研究主题。导入文献后，AI 会建议归入哪个主题。"].exists)
        shot("ipad-empty-atlas")
        tap("问书库")
        XCTAssertTrue(app.staticTexts["书库还是空的"].waitForExistence(timeout: 3))
        tap("读写分屏")
        XCTAssertTrue(app.staticTexts["还没有正在读的文献"].waitForExistence(timeout: 3))
    }

    func testPadDarkMode() throws {
        guard !isPhone else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        try launch(dark: true)
        XCTAssertTrue(app.staticTexts["研究工作台"].waitForExistence(timeout: 8))
        sleep(1)
        shot("ipad-atlas-dark")
    }

    // MARK: iPhone

    func testPhoneShell() throws {
        guard isPhone else { throw XCTSkip("iPhone only") }
        try launch()
        XCTAssertTrue(app.staticTexts["AI 已编目 · 待你确认"].waitForExistence(timeout: 8))
        for old in ["浏览", "搜索", "设置"] where old != "设置" {
            XCTAssertFalse(app.tabBars.buttons[old].exists, "旧 Tab 不应出现：\(old)")
        }
        XCTAssertFalse(app.tabBars.firstMatch.exists, "不使用系统 TabBar")
        shot("iphone-triage")
        tap("比较")
        shot("iphone-compare")
        tap("书库")
        XCTAssertTrue(app.staticTexts["书库"].waitForExistence(timeout: 3))
        sleep(2)
        shot("iphone-library")

        // G-03 主题 chip
        let chip = app.buttons.matching(identifier: "topic-chip").firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 3))
        chip.tap()
        shot("iphone-library-topic")
        app.buttons["topic-chip-all"].tap()

        // G-07 书库搜索
        let field = app.textFields["搜索文献、概念、摘录"]
        field.tap()
        field.typeText("learning")
        XCTAssertTrue(app.buttons["取消"].waitForExistence(timeout: 3))
        sleep(2)
        shot("iphone-search")
        app.buttons["取消"].tap()

        // 点文献 → 读写页（G-03 原型 openreader）；长按 → 文献详情（G-35，现有详情页）
        let firstRow = app.scrollViews.firstMatch.buttons.matching(NSPredicate(format: "label CONTAINS '·'")).firstMatch
        XCTAssertTrue(firstRow.waitForExistence(timeout: 3))
        firstRow.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS ' · p.'")).firstMatch.waitForExistence(timeout: 5))
        tap("返回")
        XCTAssertTrue(app.staticTexts["书库"].waitForExistence(timeout: 3))
        firstRow.press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["文献详情"].waitForExistence(timeout: 3))
        app.buttons["文献详情"].tap()
        sleep(1)
        shot("iphone-detail")
        // 从表单顶部往下拖，关闭详情页
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
        top.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        sleep(1)

        // G-06 导入、G-05 设置
        tap("导入")
        XCTAssertTrue(app.buttons["导入 PDF"].waitForExistence(timeout: 3))
        shot("iphone-import")
        app.buttons["从链接导入"].tap()
        sleep(1)
        app.buttons["取消"].firstMatch.tap()
        tap("设置")
        sleep(1)
        shot("iphone-settings")
        app.buttons["完成"].firstMatch.tap()

        // ✨ FAB → 问书库
        tap("问书库")
        XCTAssertTrue(app.buttons["返回"].waitForExistence(timeout: 3))
        shot("iphone-ask")
        tap("返回")
        tap("整理")
        tap("知识地图")
        sleep(1)
        shot("iphone-map")
        tap("返回")
    }

    func testPhoneEmptyStates() throws {
        guard isPhone else { throw XCTSkip("iPhone only") }
        try launch(empty: true)
        XCTAssertTrue(app.staticTexts["还没有文献"].waitForExistence(timeout: 8))
        shot("iphone-empty-triage")
        tap("书库")
        XCTAssertTrue(app.staticTexts["书库是空的"].waitForExistence(timeout: 3))
        shot("iphone-empty-library")
    }
}
