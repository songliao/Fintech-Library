import Foundation
import Observation

/// 其他 App 通过「用…打开 / Open in」送进来的 PDF 队列。
/// 系统可能同时走 AppDelegate 与 SwiftUI onOpenURL 两个入口，这里按路径做短时去重。
@MainActor
@Observable
final class IncomingPDFs {
    static let shared = IncomingPDFs()

    /// 待消费的文件 URL；冷启动时系统可能在视图出现前就投递过来
    private(set) var pending: [URL] = []
    private var seen: [String: Date] = [:]

    private init() {}

    func accept(_ urls: [URL]) {
        let now = Date()
        var fresh: [URL] = []
        for url in urls {
            guard url.isFileURL else { continue }
            let key = url.standardizedFileURL.path
            if let last = seen[key], now.timeIntervalSince(last) < 10 { continue }
            seen[key] = now
            fresh.append(url)
        }
        guard !fresh.isEmpty else { return }
        pending.append(contentsOf: fresh)
    }

    func drain() -> [URL] {
        let urls = pending
        pending.removeAll()
        return urls
    }
}
