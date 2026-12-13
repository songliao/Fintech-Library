import XCTest
import UIKit

/// M5 横向要求：动态字体（T-X3）、辅助功能（T-X4 / T-X6）、减少动态效果与降低透明度不破坏流程（T-X2 / T-X5）、
/// 性能（T-X7）、英文界面不出现中文（T-I18N）
final class V3QualityUITests: AtlasUITestCase {
    private static let hugeType = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]

    // MARK: T-X3

    func testLargestTypeKeepsKeyActionsReachable() throws {
        XCUIDevice.shared.orientation = isPhone ? .portrait : .landscapeLeft
        try launch(AtlasSeed(pending: ["lp16", "mrt10"], matrixRows: true), extra: Self.hugeType)
        if isPhone {
            XCTAssertTrue(any("待整理").waitForExistence(timeout: 10))
            shot("ax-iphone-triage", settle: 2)
            for l in ["接受", "稍后", "阅读", "问书库"] { XCTAssertTrue(button(l).isHittable, l) }
            tap("书库")
            shot("ax-iphone-library")
            tap("设置")
            XCTAssertTrue(any("编目与归档建议").waitForExistence(timeout: 5))
            shot("ax-iphone-settings")
            tap("完成")
            tap("比较")
            shot("ax-iphone-compare")
            tap("问书库")
            tap("更多")
            tap("历史对话")
            tapContaining("协方差估计误差对风险平价影响")
            shot("ax-iphone-ask", settle: 1.5)
        } else {
            XCTAssertTrue(any("研究工作台").waitForExistence(timeout: 10))
            shot("ax-ipad-atlas", settle: 2)
            XCTAssertTrue(button("导入").isHittable)
            XCTAssertTrue(button("设置").isHittable)
            tap("待整理")
            shot("ax-ipad-inbox")
            tap("文献矩阵")
            shot("ax-ipad-matrix")
            tap("问书库")
            shot("ax-ipad-ask")
            tap("读写分屏")
            shot("ax-ipad-reader", settle: 3)
        }
    }

    // MARK: T-X4 / T-X6 系统辅助功能审计

    func testAccessibilityAudit() throws {
        XCUIDevice.shared.orientation = isPhone ? .portrait : .landscapeLeft
        try launch(AtlasSeed(pending: ["lp16", "mrt10"], matrixRows: true))
        sleep(3)
        var found: [String] = []
        func audit(_ screen: String) throws {
            try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait, .hitRegion]) { issue in
                found.append("\(screen) | \(issue.compactDescription) | \(issue.element?.label ?? "-") \(issue.element?.frame.size ?? .zero)")
                return true
            }
        }
        try audit("home")
        for s in isPhone ? ["比较", "书库"] : ["待整理", "文献矩阵", "问书库", "读写分屏"] {
            tap(s)
            sleep(2)
            try audit(s)
        }
        let text = found.joined(separator: "\n")
        let a = XCTAttachment(string: text)
        a.name = "audit"
        a.lifetime = .keepAlways
        add(a)
        print("AUDIT BEGIN\n\(text)\nAUDIT END")
        XCTAssertFalse(found.contains { $0.contains("no description") || $0.contains("缺少") }, text)
    }

    // MARK: T-I18N

    func testEnglishInterfaceHasNoChinese() throws {
        XCUIDevice.shared.orientation = isPhone ? .portrait : .landscapeLeft
        // 示例数据本身是中文：只检查不在数据里的文字
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/atlas-seed")
        var data = ""
        for f in FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)!.compactMap({ $0 as? URL }) where !f.hasDirectoryPath {
            data += (try? String(contentsOf: f, encoding: .utf8)) ?? ""
        }
        let known = Set(data.split { !Self.isHan($0) }.map(String.init))
        try launch(AtlasSeed(pending: ["lp16", "mrt10"]), ai: nil, extra: ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"])
        sleep(3)
        var leaks: Set<String> = []
        func scan(_ screen: String) {
            let labels = app.descendants(matching: .any).allElementsBoundByAccessibilityElement.map { $0.label }
            for l in labels {
                for run in l.split(whereSeparator: { !Self.isHan($0) }).map(String.init) where !known.contains(run) && !data.contains(run) {
                    leaks.insert("\(screen): \(run) ← \(l.prefix(60))")
                }
            }
            shot("en-\(isPhone ? "iphone" : "ipad")-\(screen)")
        }
        scan("home")
        for s in isPhone ? ["Compare", "Library"] : ["Inbox", "Matrix", "Ask library"] {
            tap(s)
            sleep(1)
            scan(s)
        }
        tap("Settings")
        sleep(1)
        scan("Settings")
        XCTAssertTrue(leaks.isEmpty, "英文界面出现中文：\(leaks.sorted())")
    }

    private static func isHan(_ c: Character) -> Bool {
        c.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) }
    }

    // MARK: T-X7 300 篇文献、1000 张卡

    func testLargeLibraryPerformance() throws {
        XCUIDevice.shared.orientation = isPhone ? .portrait : .landscapeLeft
        var seed = AtlasSeed()
        seed.bulkDocs = 292
        seed.bulkCards = 959
        try launch(seed)
        XCTAssertTrue(any(isPhone ? "待整理" : "300 篇 · 5 个主题 · 1,000 张知识卡").waitForExistence(timeout: 10))
        // 第二次启动（数据已就绪）测首屏
        app.launchArguments.removeAll { $0 == "-resetStore" }
        app.launchEnvironment["FLIB_FPS"] = "1"
        app.terminate()
        let t0 = Date()
        app.launch()
        XCTAssertTrue(any(isPhone ? "待整理" : "300 篇 · 5 个主题 · 1,000 张知识卡").waitForExistence(timeout: 10))
        print("PERF launch_to_first_screen=\(String(format: "%.2f", Date().timeIntervalSince(t0)))s（含 XCTest 启动与轮询开销）")
        if isPhone { tap("知识地图") }
        sleep(2)
        shot("perf-\(isPhone ? "iphone" : "ipad")-map")
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: isPhone ? 0.3 : 0.45))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: isPhone ? 0.8 : 0.62, dy: isPhone ? 0.42 : 0.6))
        for _ in 0..<3 {
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: 300, thenHoldForDuration: 0)
            to.press(forDuration: 0.05, thenDragTo: from, withVelocity: 300, thenHoldForDuration: 0)
        }
        if isPhone {
            tap("返回")
            tap("书库")
            app.swipeUp(velocity: .fast)
            app.swipeUp(velocity: .fast)
            shot("perf-iphone-library")
        }
    }
}
