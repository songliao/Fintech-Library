import Foundation
import CoreGraphics

/// G-12 地图自动布局：主题均匀分布在区域内的椭圆上，文献靠近所属主题（主题内聚），
/// 再做确定性的力导向松弛（排斥 + 向主题弹簧），全部限制在给定区域内（区域已避开侧栏 / 检查器 / Dock）。
/// 单个主题超过 `foldLimit` 篇时，多出来的只属于该主题的文献折叠成「+n 篇」节点。
enum AtlasLayout {
    struct DocInput: Hashable {
        var id: String
        var topicIds: [String]
    }

    struct Fold: Hashable {
        var topicId: String
        var hidden: [String]
        var point: CGPoint
    }

    struct Result: Equatable {
        var topics: [String: CGPoint] = [:]
        var docs: [String: CGPoint] = [:]
        var folds: [Fold] = []
    }

    static let foldLimit = 12

    @MainActor private static var cache: [String: Result] = [:]

    /// 同样输入只算一次（拖动 / 缩放时视图会频繁重绘）
    @MainActor
    static func cached(topics: [String], docs: [DocInput], region: CGRect,
                       expanded: Set<String>, nodeScale: CGFloat) -> Result {
        let key = [topics.joined(separator: ","),
                   docs.map { $0.id + ":" + $0.topicIds.joined(separator: "+") }.joined(separator: "|"),
                   "\(region.integral)", expanded.sorted().joined(separator: ","), "\(nodeScale)"].joined(separator: "#")
        if let hit = cache[key] { return hit }
        let r = compute(topics: topics, docs: docs, region: region, expanded: expanded, nodeScale: nodeScale)
        if cache.count > 16 { cache.removeAll() }
        cache[key] = r
        return r
    }

    static func compute(topics: [String], docs: [DocInput], region: CGRect,
                        expanded: Set<String> = [], iterations: Int = 220, nodeScale: CGFloat = 1) -> Result {
        var result = Result()
        guard region.width > 40, region.height > 40 else { return result }
        let center = CGPoint(x: region.midX, y: region.midY)

        // 1. 主题锚点：椭圆，从正上方顺时针
        // 横向给主题胶囊的半宽留位置，长主题名也不会伸到两侧面板下面
        let rx = min(region.width * 0.38, region.width / 2 - 110 * max(nodeScale, 0.6)), ry = region.height * 0.38
        for (i, t) in topics.enumerated() {
            if topics.count == 1 {
                result.topics[t] = center
            } else {
                let a = 2 * Double.pi * Double(i) / Double(topics.count) - Double.pi / 2
                result.topics[t] = CGPoint(x: center.x + rx * CGFloat(cos(a)), y: center.y + ry * CGFloat(sin(a)))
            }
        }

        // 2. 折叠：只属于单个主题、且该主题超过上限的部分
        var visible = docs
        var perTopic: [String: [String]] = [:]
        for d in docs where d.topicIds.count == 1 { perTopic[d.topicIds[0], default: []].append(d.id) }
        var hiddenIds = Set<String>()
        for t in topics {
            let members = docs.filter { $0.topicIds.contains(t) }
            guard members.count > foldLimit, !expanded.contains(t), let only = perTopic[t] else { continue }
            let overflow = members.count - (foldLimit - 1)
            let hide = Array(only.suffix(min(overflow, only.count)))
            guard !hide.isEmpty, let anchor = result.topics[t] else { continue }
            hiddenIds.formUnion(hide)
            let dir = unit(from: center, to: anchor)
            result.folds.append(Fold(topicId: t, hidden: hide,
                                     point: CGPoint(x: anchor.x + dir.x * 70 * nodeScale, y: anchor.y + dir.y * 70 * nodeScale)))
        }
        visible.removeAll { hiddenIds.contains($0.id) }

        // 3. 初始位置：所属主题锚点的平均值 + 由 id 决定的偏移（确定性）
        var pos: [String: CGPoint] = [:]
        var target: [String: CGPoint] = [:]
        for d in visible {
            let anchors = d.topicIds.compactMap { result.topics[$0] }
            let base = anchors.isEmpty ? center : CGPoint(x: anchors.map(\.x).reduce(0, +) / CGFloat(anchors.count),
                                                          y: anchors.map(\.y).reduce(0, +) / CGFloat(anchors.count))
            target[d.id] = base
            let h = stableHash(d.id)
            let a = Double(h % 360) * .pi / 180
            let r = (70 + CGFloat(h % 40)) * nodeScale
            pos[d.id] = CGPoint(x: base.x + r * CGFloat(cos(a)), y: base.y + r * CGFloat(sin(a)))
        }

        // 4. 力导向松弛（主题固定）
        // 互不遮挡所需的最小间距（椭圆半轴）：主题胶囊横向更宽
        let minDoc = CGSize(width: 118 * max(nodeScale, 0.76), height: 96 * nodeScale)
        let minTopic = CGSize(width: 160 * max(nodeScale, 0.76), height: 112 * nodeScale)
        let ids = visible.map(\.id)
        let inset = region.insetBy(dx: 30 * nodeScale, dy: 34 * nodeScale)
        for step in 0..<iterations {
            let cool = 1 - CGFloat(step) / CGFloat(iterations)
            var delta: [String: CGPoint] = [:]
            for (i, a) in ids.enumerated() {
                guard let pa = pos[a] else { continue }
                var f = CGPoint.zero
                for b in ids[(i + 1)...] {
                    guard let pb = pos[b] else { continue }
                    let push = repel(pa, pb, minDist: minDoc)
                    f.x += push.x; f.y += push.y
                    delta[b, default: .zero].x -= push.x
                    delta[b, default: .zero].y -= push.y
                }
                for (_, pt) in result.topics {
                    let push = repel(pa, pt, minDist: minTopic)
                    f.x += push.x * 1.5; f.y += push.y * 1.5
                }
                for fold in result.folds {
                    let push = repel(pa, fold.point, minDist: minDoc)
                    f.x += push.x; f.y += push.y
                }
                if let t = target[a] {
                    f.x += (t.x - pa.x) * 0.02
                    f.y += (t.y - pa.y) * 0.02
                }
                delta[a, default: .zero].x += f.x
                delta[a, default: .zero].y += f.y
            }
            for id in ids {
                guard var p = pos[id], let d = delta[id] else { continue }
                p.x += max(-12, min(12, d.x)) * cool
                p.y += max(-12, min(12, d.y)) * cool
                p.x = min(max(p.x, inset.minX), inset.maxX)
                p.y = min(max(p.y, inset.minY), inset.maxY)
                pos[id] = p
            }
        }
        result.docs = pos
        return result
    }

    private static func repel(_ a: CGPoint, _ b: CGPoint, minDist m: CGSize) -> CGPoint {
        var dx = a.x - b.x, dy = a.y - b.y
        if abs(dx) < 0.01 && abs(dy) < 0.01 { dx = 1; dy = 0.5 }
        let d = ((dx / m.width) * (dx / m.width) + (dy / m.height) * (dy / m.height)).squareRoot()
        guard d < 1 else { return .zero }
        let k = (1 - d) / max(d, 0.05) * 0.5
        return CGPoint(x: dx * k, y: dy * k)
    }

    private static func unit(from a: CGPoint, to b: CGPoint) -> CGPoint {
        let dx = b.x - a.x, dy = b.y - a.y
        let d = max(0.001, (dx * dx + dy * dy).squareRoot())
        return d < 1 ? CGPoint(x: 0, y: -1) : CGPoint(x: dx / d, y: dy / d)
    }

    /// 跨进程稳定的哈希（Swift 的 hashValue 每次启动都会变）
    static func stableHash(_ s: String) -> Int {
        var h: UInt64 = 1469598103934665603
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return Int(h % 1_000_003)
    }
}
