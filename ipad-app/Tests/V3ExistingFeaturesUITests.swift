import XCTest
import UIKit

/// T-U12 / T-U13：旧界面删除后，现有功能在新骨架里仍然可用
/// （用学术骇客打开、从链接导入、文献详情与删除撤销、AI 重排阅读器、关于）
final class V3ExistingFeaturesUITests: AtlasUITestCase {
    private var fixtures: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures") }

    private func relaunch(_ env: [String: String]) {
        app.terminate()
        for (k, v) in env { app.launchEnvironment[k] = v }
        app.launch()
    }

    func testOpenInImportsAndOpensPDF() throws {
        XCUIDevice.shared.orientation = isPhone ? .portrait : .landscapeLeft
        let pdf = FileManager.default.temporaryDirectory.appendingPathComponent("OpenIn-\(UUID().uuidString).pdf")
        try AtlasSeed.pdf().write(to: pdf)
        addTeardownBlock { try? FileManager.default.removeItem(at: pdf) }
        try launch()
        relaunch(["FLIB_OPEN_IN_PDF": pdf.path, "FLIB_OPEN_IN_DELAY": "2"])
        XCTAssertTrue(app.otherElements["PDF 原文阅读区"].firstMatch.waitForExistence(timeout: 15), "投递的 PDF 应导入并打开原文")
        shot("existing-open-in")
        button("返回").tap()
        XCTAssertTrue(any(isPhone ? "AI 已编目 · 待你确认" : "研究工作台").waitForExistence(timeout: 8))
    }

    func testImportFromLinkGoesToInbox() throws {
        XCUIDevice.shared.orientation = isPhone ? .portrait : .landscapeLeft
        try launch()
        relaunch(["FLIB_WEB_IMPORT_FIXTURE": fixtures.appendingPathComponent("wechat-article.html").path])
        if isPhone { tap("书库") }
        tap("导入")
        tap("从链接导入")
        XCTAssertTrue(any("会离线保存标题、作者、发布时间、正文与图片，并进入「待整理」。").waitForExistence(timeout: 5))
        let buttons = app.buttons.matching(NSPredicate(format: "label == '导入'"))
        buttons.element(boundBy: buttons.count - 1).tap()
        XCTAssertTrue(any("已保存《雪球期权定价与波动率曲面：一个实证检验》到书库").waitForExistence(timeout: 20))
        shot("existing-link-import")
        if !isPhone {
            tap("待整理")
            XCTAssertTrue(any("雪球期权定价与波动率曲面：一个实证检验").waitForExistence(timeout: 5))
        }
    }

    func testDetailDeleteAndUndo() throws {
        XCUIDevice.shared.orientation = isPhone ? .portrait : .landscapeLeft
        try launch()
        let title = "Returns to Buying Winners and Selling Losers"
        if isPhone { tap("书库") }
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        // iPhone 书库是懒加载列表：滚到目标行出现并可点为止
        if isPhone { for _ in 0..<4 where !(row.exists && row.isHittable) { app.swipeUp() } }
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.press(forDuration: 1.2)
        tap("文献详情")
        XCTAssertTrue(app.navigationBars["文献详情"].waitForExistence(timeout: 5))
        shot("existing-detail")
        let del = app.buttons["删除这篇文献"].firstMatch
        for _ in 0..<6 where !(del.exists && del.isHittable) { app.swipeUp() }
        del.tap()
        app.buttons.matching(NSPredicate(format: "label == '删除'")).firstMatch.tap()
        XCTAssertTrue(any("已删除 「\(title)」").waitForExistence(timeout: 5))
        tap("撤销")
        XCTAssertTrue(any("已恢复删除的文献").waitForExistence(timeout: 5))
        if isPhone { for _ in 0..<4 where !row.exists { app.swipeUp() } }
        XCTAssertTrue(row.waitForExistence(timeout: 5))
    }

    func testAboutFromSettings() throws {
        XCUIDevice.shared.orientation = isPhone ? .portrait : .landscapeLeft
        try launch(extra: UsageArgument.make())
        if isPhone { tap("书库") }
        tap("设置")
        XCTAssertTrue(any("AI 用量 · 本月（千 tokens）").waitForExistence(timeout: 5))
        shot("settings-\(isPhone ? "iphone" : "ipad")")
        let about = app.buttons.matching(NSPredicate(format: "label CONTAINS '版本 1.9.0'")).firstMatch
        for _ in 0..<4 where !(about.exists && about.isHittable) { app.scrollViews.firstMatch.swipeUp() }
        about.tap()
        XCTAssertTrue(app.staticTexts["Scholar Hacker"].waitForExistence(timeout: 5))
        shot("existing-about")
    }
}
