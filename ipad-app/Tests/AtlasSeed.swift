import XCTest
import UIKit

/// 与原型相同的 8 篇示例数据（Tests/Fixtures/atlas-seed，T-Q2）。每个用例复制一份再按需改写，不进 App。
struct AtlasSeed {
    var pending: [String] = ["mrt10", "lp16"]
    /// 把 LW04 也放进「风险平价与分散化」，与原型矩阵的三行一致
    var matrixRows = false
    /// 待整理文献不带 AI 建议（生成中 / 失败 / 无 Key 状态）
    var stripSuggestions = false
    /// 追加的大数据量（T-X7）
    var bulkDocs = 0
    var bulkCards = 0

    static let riskParity = "风险平价与分散化"

    func write() throws -> URL {
        let fm = FileManager.default
        let src = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/atlas-seed")
        let dir = fm.temporaryDirectory.appendingPathComponent("atlas-\(UUID().uuidString)")
        try fm.copyItem(at: src, to: dir)
        try fm.createDirectory(at: dir.appendingPathComponent("pdfs"), withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("seed.json")
        var seed = try json(url)
        var docs = seed["docs"] as! [String: [String: Any]]
        var order = seed["order"] as! [String]
        for id in pending {
            var t = docs["\(id).pdf"]!["triage"] as! [String: Any]
            t["status"] = "pending"
            if stripSuggestions { t = ["status": "pending"] }
            docs["\(id).pdf"]!["triage"] = t
        }
        if stripSuggestions {
            // 编目需要能读到正文的 PDF
            for id in pending { try Self.pdf().write(to: dir.appendingPathComponent("pdfs/\(id).pdf")) }
        }
        // 待整理队列按书库顺序显示：把 pending 按给定顺序放到最前或保持原位
        let queue = pending.map { "\($0).pdf" }
        let slots = order.indices.filter { queue.contains(order[$0]) }
        for (slot, id) in zip(slots, queue) { order[slot] = id }
        if matrixRows {
            let topics = try json(dir.appendingPathComponent("knowledge/topics.json"))["items"] as! [[String: Any]]
            let rp = topics.first { $0["name"] as? String == Self.riskParity }!["id"] as! String
            docs["lw04.pdf"]!["topics"] = [Self.riskParity] + (docs["lw04.pdf"]!["topics"] as! [String])
            docs["lw04.pdf"]!["topicIds"] = [rp] + (docs["lw04.pdf"]!["topicIds"] as! [String])
        }
        if bulkDocs > 0 {
            let topics = try json(dir.appendingPathComponent("knowledge/topics.json"))["items"] as! [[String: Any]]
            for i in 0..<bulkDocs {
                let t = topics[i % topics.count]
                let id = "bulk-\(i).pdf"
                docs[id] = ["title": "Bulk Paper \(i) on Factor Investing", "authors": ["Author\(i) Name", "Second Person"], "year": 1990 + i % 35,
                            "type": "paper", "venue": "Journal of Tests", "topics": [t["name"]!], "topicIds": [t["id"]!], "tags": [],
                            "abstract": "", "status": "unread", "rating": 0, "favorite": false, "notes": "", "pages": 10,
                            "tldr": "批量测试文献 \(i)", "methods": ["方法 \(i % 9)"]]
                order.append(id)
            }
            let cardsURL = dir.appendingPathComponent("knowledge/cards.json")
            var env = try json(cardsURL)
            var cards = env["items"] as! [[String: Any]]
            for i in 0..<bulkCards {
                cards.append(["id": "bulk-\(i)", "kind": "excerpt", "topicId": topics[i % topics.count]["id"]!, "text": "批量知识卡 \(i)", "tags": [],
                              "docRefs": ["bulk-\(i % max(1, bulkDocs)).pdf"], "createdAt": Double(i), "updatedAt": Double(i)])
            }
            env["items"] = cards
            try JSONSerialization.data(withJSONObject: env).write(to: cardsURL)
        }
        seed["docs"] = docs
        seed["order"] = order
        try JSONSerialization.data(withJSONObject: seed).write(to: url)
        return dir
    }

    static func pdf(_ text: String = "Sample text for cataloging. " + String(repeating: "Covariance estimation and portfolio construction. ", count: 6)) -> Data {
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        return UIGraphicsPDFRenderer(bounds: page).pdfData { ctx in
            ctx.beginPage()
            (text as NSString).draw(in: page.insetBy(dx: 72, dy: 72), withAttributes: [.font: UIFont(name: "Times New Roman", size: 14) ?? .systemFont(ofSize: 14)])
        }
    }

    private func json(_ url: URL) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    }
}

/// V3 UI 测试公用：启动、截图、查找
class AtlasUITestCase: XCTestCase {
    var app: XCUIApplication!
    var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    /// ai: "1" 固定回复 / "fail" / "slow" / nil = 没有 API Key
    func launch(_ seed: AtlasSeed? = AtlasSeed(), ai: String? = "1", dark: Bool = false, offline: Bool = false,
                extra: [String] = []) throws {
        continueAfterFailure = true
        let dir: URL
        if let seed {
            dir = try seed.write()
        } else {
            dir = FileManager.default.temporaryDirectory.appendingPathComponent("atlas-empty-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        app?.terminate()
        app = XCUIApplication()
        app.launchEnvironment["FLIB_SEED_DIR"] = dir.path
        app.launchEnvironment["FLIB_UI_TEST"] = "1"
        if let ai { app.launchEnvironment["FLIB_AI_FAKE"] = ai }
        if offline { app.launchEnvironment["FLIB_OFFLINE"] = "1" }
        app.launchArguments += ["-resetStore", "-appTheme", dark ? "dark" : "light"] + extra
        app.launch()
    }

    func shot(_ name: String, settle: Double = 0.8) {
        Thread.sleep(forTimeInterval: settle)
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func any(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    func button(_ label: String) -> XCUIElement { app.buttons[label].firstMatch }

    func tap(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let el = button(label)
        XCTAssertTrue(el.waitForExistence(timeout: 6), "找不到按钮：\(label)", file: file, line: line)
        if el.exists { el.tap() }
    }

    func tapContaining(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let el = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(el.waitForExistence(timeout: 6), "找不到按钮：\(text)", file: file, line: line)
        if el.exists { el.tap() }
    }

    /// 点弹出层外的空白处收起
    func dismissPopover(_ dx: CGFloat = 0.45, _ dy: CGFloat = 0.9) {
        app.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: dy)).tap()
        Thread.sleep(forTimeInterval: 0.5)
    }
}
