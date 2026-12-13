import XCTest
import UIKit

/// M4：文献矩阵（T-U8）、比较（T-U9）、问书库（T-U10 / T-U11）。AI 用 DEBUG 假回复（FLIB_AI_FAKE）。
final class V3CrossDocUITests: XCTestCase {
    var app: XCUIApplication!
    private var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    private func launch(fake: String = "1") throws {
        continueAfterFailure = false
        guard let seed = ProcessInfo.processInfo.environment["FLIB_SEED_DIR"], !seed.isEmpty else {
            throw XCTSkip("需要 FLIB_SEED_DIR 种子目录")
        }
        app = XCUIApplication()
        app.launchEnvironment["FLIB_SEED_DIR"] = seed
        app.launchEnvironment["FLIB_UI_TEST"] = "1"
        app.launchEnvironment["FLIB_AI_FAKE"] = fake
        app.launchArguments += ["-resetStore", "-appTheme", "light"]
        app.launch()
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func button(_ s: String) -> XCUIElement { app.buttons[s].firstMatch }
    private func any(_ s: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch
    }

    func testPadMatrix() throws {
        guard !isPhone else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        try launch()
        button("文献矩阵").tap()
        XCTAssertTrue(any("文献矩阵 · ").waitForExistence(timeout: 5))
        XCTAssertTrue(any("AI 从每篇文献抽取同一组维度").exists)
        XCTAssertTrue(any("示例抽取：method").waitForExistence(timeout: 8))
        XCTAssertTrue(any("两篇文献都依据原文给出结论").waitForExistence(timeout: 8))
        XCTAssertTrue(any("基于上表 1 篇，不引入外部观点").exists)
        shot("m4-ipad-matrix")

        // G-19 添加维度
        button("添加维度").tap()
        XCTAssertTrue(app.textFields["例如：样本区间、资产类别、是否开源代码"].waitForExistence(timeout: 3))
        shot("m4-ipad-adddim")
        button("样本区间").tap()
        button("添加").tap()
        XCTAssertTrue(any("AI 正在为 1 篇文献抽取「样本区间」").waitForExistence(timeout: 3))
        XCTAssertTrue(any("示例抽取：d-").waitForExistence(timeout: 8))
        shot("m4-ipad-newcol")

        // G-21 单元格菜单 → 编辑
        any("示例抽取：method").tap()
        XCTAssertTrue(button("在原文中查看").waitForExistence(timeout: 3))
        XCTAssertTrue(button("重新抽取").exists)
        shot("m4-ipad-cell")
        button("编辑").tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText(" 手改")
        app.alerts.buttons["完成"].tap()
        XCTAssertTrue(any("已改").waitForExistence(timeout: 3))

        // G-20 导出
        button("导出").tap()
        button("拷贝为 Markdown 表格").tap()
        XCTAssertTrue(any("已拷贝 Markdown 表格（含页码）").waitForExistence(timeout: 3))

        // 侧栏切换主题：仍在矩阵屏
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Databases'")).firstMatch.tap()
        XCTAssertTrue(any("文献矩阵 · ").waitForExistence(timeout: 3))
    }

    func testPadAsk() throws {
        guard !isPhone else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        try launch()
        button("问书库").tap()
        XCTAssertTrue(any("范围：全部书库 · 5 篇 · 只依据书库原文作答").waitForExistence(timeout: 5))
        sleep(3) // 等本机索引建好
        let field = app.textFields["问你的书库…"]
        field.tap()
        field.typeText("learning\n")
        XCTAssertTrue(any("第一句结论来自原文").waitForExistence(timeout: 10))
        XCTAssertTrue(any("回答 · 引用").waitForExistence(timeout: 5))
        XCTAssertTrue(any("来源 1 · 第").waitForExistence(timeout: 5))
        XCTAssertTrue(button("追问一").waitForExistence(timeout: 5))
        shot("m4-ipad-ask")
        // 正文内嵌的编号 chip（链接）
        let chip2 = app.links.matching(NSPredicate(format: "label CONTAINS '2'")).firstMatch
        XCTAssertTrue(chip2.waitForExistence(timeout: 3))
        chip2.tap()
        XCTAssertTrue(any("来源 2 · 第").waitForExistence(timeout: 3))
        shot("m4-ipad-ask-cite2")
        button("复制（含引用）").tap()
        XCTAssertTrue(any("已复制，引用附在文末").waitForExistence(timeout: 3))
        button("存为知识卡").tap()
        XCTAssertTrue(any("已存为知识卡 →").waitForExistence(timeout: 3))

        // G-28 历史、G-24 范围
        button("历史").tap()
        XCTAssertTrue(any("历史对话").waitForExistence(timeout: 3))
        shot("m4-ipad-history")
        app.tap()
        button("提问范围").tap()
        XCTAssertTrue(any("在全部 5 篇文献中检索作答").waitForExistence(timeout: 3))
        shot("m4-ipad-scope")
        app.buttons["选择主题"].tap()
        XCTAssertTrue(any("已选 0 个主题").waitForExistence(timeout: 3))
        app.buttons["全部书库"].tap()

        // 新对话 + 无依据（G-27）
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        button("新对话").tap()
        field.tap()
        field.typeText("NOEVIDENCE\n")
        XCTAssertTrue(any("没有找到依据").waitForExistence(timeout: 8))
        XCTAssertTrue(any("书库里没有找到相关内容。").exists)
        XCTAssertTrue(button("扩大提问范围").exists)
        shot("m4-ipad-noevidence")
    }

    func testPadAskAndMatrixFailure() throws {
        guard !isPhone else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        try launch(fake: "fail")
        button("文献矩阵").tap()
        XCTAssertTrue(any("抽取失败").waitForExistence(timeout: 8))
        shot("m4-ipad-matrix-error")
        button("问书库").tap()
        sleep(3)
        let field = app.textFields["问你的书库…"]
        field.tap()
        field.typeText("learning\n")
        XCTAssertTrue(any("回答失败：").waitForExistence(timeout: 10))
        XCTAssertTrue(button("重试").exists)
        shot("m4-ipad-ask-error")
    }

    func testPhoneCompareAndAsk() throws {
        guard isPhone else { throw XCTSkip("iPhone only") }
        try launch()
        button("比较").tap()
        XCTAssertTrue(any("示例抽取：method").waitForExistence(timeout: 8))
        XCTAssertTrue(any("示例：两篇方法不同。").waitForExistence(timeout: 8))
        shot("m4-iphone-compare")
        app.buttons["数据与样本"].tap()
        XCTAssertTrue(any("示例抽取：data").waitForExistence(timeout: 3))
        button("比较哪个主题").tap()
        XCTAssertTrue(any("比较哪个主题").waitForExistence(timeout: 3))
        app.popovers.buttons.matching(NSPredicate(format: "label CONTAINS 'Databases'")).firstMatch.tap()
        XCTAssertTrue(any("Databases · 1 篇").waitForExistence(timeout: 3))

        // ✨ → 问书库
        button("问书库").tap()
        XCTAssertTrue(any("问书库 · 5 篇").waitForExistence(timeout: 3))
        sleep(2)
        let field = app.textFields["继续追问…"]
        field.tap()
        field.typeText("learning\n")
        XCTAssertTrue(any("第一句结论来自原文").waitForExistence(timeout: 10))
        XCTAssertTrue(any("引用").exists)
        XCTAssertFalse(button("追问一").exists, "iPhone 不显示追问 chip（G-23）")
        shot("m4-iphone-ask")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '引用 1，'")).firstMatch.tap()
        XCTAssertTrue(any("打开原文第").waitForExistence(timeout: 3))
        shot("m4-iphone-cite-sheet")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
        XCTAssertFalse(any("打开原文第").waitForExistence(timeout: 1))
        button("更多").tap()
        XCTAssertTrue(button("复制全部（含引用）").waitForExistence(timeout: 3))
        shot("m4-iphone-more")
    }
}
