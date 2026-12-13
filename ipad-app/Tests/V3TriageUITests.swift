import XCTest
import UIKit

/// M2：待整理（T-U4 / T-U5）、知识地图与检查器（T-U2 / T-U3）、Dock 筛选（G-11）
final class V3TriageUITests: XCTestCase {
    var app: XCUIApplication!
    private var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    /// 复制种子库，把最后两篇改成「待整理」并带 AI 建议（UI 测试不联网）
    private func launch() throws {
        continueAfterFailure = false
        guard let src = ProcessInfo.processInfo.environment["FLIB_SEED_DIR"], !src.isEmpty else {
            throw XCTSkip("需要 FLIB_SEED_DIR 种子目录")
        }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("v3-triage-\(UUID().uuidString)")
        try fm.copyItem(at: URL(fileURLWithPath: src), to: dir)
        addTeardownBlock { try? fm.removeItem(at: dir) }
        let seedURL = dir.appendingPathComponent("seed.json")
        var seed = try JSONSerialization.jsonObject(with: Data(contentsOf: seedURL)) as! [String: Any]
        var docs = seed["docs"] as! [String: [String: Any]]
        let order = seed["order"] as! [String]
        for (i, id) in order.enumerated() {
            docs[id]?["tldr"] = "测试速览 \(i + 1)：用于验证 AI 一句话卡片。"
            docs[id]?["methods"] = i < 2 ? ["深度学习"] : ["随机过程"]
        }
        for id in order.suffix(2) {
            docs[id]?["topics"] = []
            docs[id]?["topicIds"] = []
            docs[id]?["triage"] = ["status": "pending", "suggestedNewTopic": "机器学习", "confidence": 86,
                                   "reason": "方法与数据都属于机器学习"]
        }
        seed["docs"] = docs
        try JSONSerialization.data(withJSONObject: seed).write(to: seedURL)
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

    func testPadAtlasInspectorAndInbox() throws {
        guard !isPhone else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        try launch()
        XCTAssertTrue(app.staticTexts["研究工作台"].waitForExistence(timeout: 8))
        // 地图：主题节点 + 检查器
        let topicNode = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '主题，'")).firstMatch
        XCTAssertTrue(topicNode.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["关系"].waitForExistence(timeout: 5))
        XCTAssertTrue(button("阅读").exists)
        XCTAssertTrue(button("问它").exists)
        sleep(1)
        shot("m2-ipad-atlas")

        // 点文献节点 → 检查器换成该文献
        let node = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '文献，'")).element(boundBy: 1)
        node.tap()
        sleep(1)
        shot("m2-ipad-node")

        // 点主题 → 聚焦
        topicNode.tap()
        sleep(1)
        shot("m2-ipad-topic-focus")
        topicNode.tap()

        // Dock 筛选
        for r in ["引用", "同方法", "我的笔记"] {
            button(r).tap()
            sleep(1)
            shot("m2-ipad-rel-\(r)")
        }
        button("全部关系").tap()
        button("缩放").tap()
        XCTAssertTrue(app.staticTexts["缩放：双指捏合；双击节点聚焦"].waitForExistence(timeout: 3))

        // 待整理面板
        let inbox = button("待整理")
        XCTAssertEqual(inbox.value as? String, "2")
        inbox.tap()
        XCTAssertTrue(app.staticTexts["待整理 · 2"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["理由：方法与数据都属于机器学习"].firstMatch.exists)
        shot("m2-ipad-inbox")

        // 换主题 → 手动选择
        button("换主题…").tap()
        XCTAssertTrue(app.staticTexts["归入研究主题"].waitForExistence(timeout: 3))
        shot("m2-ipad-change-topic")
        app.popovers.buttons.matching(NSPredicate(format: "label CONTAINS 'Physics'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["你选择了其他主题，接受后按你的选择归档"].waitForExistence(timeout: 3))

        // 接受 → Toast，数量减一
        button("接受").tap()
        XCTAssertTrue(app.staticTexts["✓ 已归入「Physics」，地图已更新"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["待整理 · 1"].waitForExistence(timeout: 3))

        // 稍后 → 稍后再看分组 → 移回
        button("稍后").tap()
        XCTAssertTrue(app.staticTexts["稍后再看 · 1"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["全部整理完毕"].exists)
        shot("m2-ipad-later")
        button("移回").tap()
        XCTAssertTrue(app.staticTexts["待整理 · 1"].waitForExistence(timeout: 3))
        button("接受").tap()
        XCTAssertTrue(app.staticTexts["全部整理完毕"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["机器学习"].waitForExistence(timeout: 3), "接受 AI 建议的新主题后侧栏出现该主题")
        shot("m2-ipad-inbox-empty")

        // 点地图节点 → 待整理面板关闭、显示检查器
        node.tap()
        XCTAssertTrue(app.staticTexts["关系"].waitForExistence(timeout: 3))
    }

    func testPadPortraitInspectorAtBottom() throws {
        guard !isPhone else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .portrait
        try launch()
        XCTAssertTrue(app.staticTexts["关系"].waitForExistence(timeout: 8))
        sleep(1)
        shot("m2-ipadp-atlas")
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func testPhoneStackSwipesAndMap() throws {
        guard isPhone else { throw XCTSkip("iPhone only") }
        try launch()
        XCTAssertTrue(app.staticTexts["右滑接受 · 左滑稍后 · 上滑立即阅读"].waitForExistence(timeout: 8))
        XCTAssertEqual(button("整理").value as? String, "2")
        sleep(1)
        shot("m2-iphone-stack")

        // 点建议条 → 换主题菜单
        app.buttons.matching(NSPredicate(format: "label CONTAINS '建议归入'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["归入研究主题"].waitForExistence(timeout: 3))
        shot("m2-iphone-change-topic")
        app.popovers.buttons.matching(NSPredicate(format: "label CONTAINS 'Physics'")).firstMatch.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS '手动选择'")).firstMatch.waitForExistence(timeout: 3))

        // 右滑接受
        let card = app.staticTexts["右滑接受 · 左滑稍后 · 上滑立即阅读"].firstMatch
        let start = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 260, dy: 0)))
        XCTAssertTrue(app.staticTexts["✓ 已归入「Physics」，地图已更新"].waitForExistence(timeout: 3))

        // 点 🕒 稍后
        sleep(1)
        button("稍后").tap()
        XCTAssertTrue(app.staticTexts["收件箱清空"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["1 篇文献已归入主题，知识地图已更新"].exists)
        shot("m2-iphone-done")
        button("全部移回").tap()
        XCTAssertTrue(app.staticTexts["右滑接受 · 左滑稍后 · 上滑立即阅读"].waitForExistence(timeout: 3))

        // 简化地图
        button("知识地图").tap()
        XCTAssertTrue(button("阅读").waitForExistence(timeout: 3))
        sleep(1)
        shot("m2-iphone-map")
        button("返回").tap()
    }
}
