import SwiftUI
import os

/// T-U2 知识地图画布（iPad 与 iPhone 简化地图共用，iPhone 节点更小 · G-04）
struct AtlasMapView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    /// 布局区域（已避开侧栏、检查器、Dock）
    var region: CGRect
    var small = false

    @State private var expanded: Set<String> = []
    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var drag: CGSize = .zero

    var body: some View {
        // T-X7：拖动时只平移整层，节点与连线不重算；松手后再把位移并入 offset
        AtlasLayer(region: region, small: small, scale: scale * pinch, pan: offset,
                   expandedIDs: expanded, onExpand: { expanded.insert($0) }, onFocus: { focus(on: $0) })
            // 带闭包参数的视图默认每帧都会重算；按数值比较后，拖动期间完全不重算
            .equatable()
            .offset(drag)
            .background { Color.clear.contentShape(Rectangle()) }
            .contentShape(Rectangle())
            .gesture(
                SimultaneousGesture(
                    MagnifyGesture().updating($pinch) { v, st, _ in st = v.magnification }
                        .onEnded { v in scale = min(3, max(0.5, scale * v.magnification)) },
                    DragGesture(minimumDistance: 8).updating($drag) { v, st, _ in st = v.translation }
                        .onEnded { v in offset.width += v.translation.width; offset.height += v.translation.height }
                )
            )
            .modifier(FrameProbe(active: drag != .zero))
            .animation(.spring(duration: 0.3), value: router.selectedDoc)
            .animation(.easeInOut(duration: 0.25), value: router.focusTopic)
            .animation(.easeInOut(duration: 0.25), value: router.relation)
    }

    /// 双击节点聚焦：放大并把它移到区域中心
    private func focus(on id: String) {
        router.selectedDoc = id
        router.inboxOpen = false
        let docs = store.data.order.compactMap { store.data.docs[$0] }
        let layout = AtlasLayout.cached(topics: store.knowledge.topics.map(\.id),
                                         docs: docs.map { .init(id: $0.id, topicIds: $0.topicIds ?? []) },
                                         region: region, expanded: expanded, nodeScale: small ? 0.6 : 1)
        guard let p = layout.docs[id] else { return }
        withAnimation(.spring(duration: 0.4)) {
            scale = 1.4
            offset = CGSize(width: -(p.x - region.midX) * 1.4, height: -(p.y - region.midY) * 1.4)
        }
    }
}

/// 地图的连线与节点（不含手势中的位移）
private struct AtlasLayer: View, Equatable {
    nonisolated static func == (a: AtlasLayer, b: AtlasLayer) -> Bool {
        a.region == b.region && a.small == b.small && a.scale == b.scale && a.pan == b.pan && a.expandedIDs == b.expandedIDs
    }

    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    var region: CGRect
    var small: Bool
    var scale: CGFloat
    var pan: CGSize
    var expandedIDs: Set<String>
    var onExpand: (String) -> Void
    var onFocus: (String) -> Void

    var body: some View {
        let docs = store.data.order.compactMap { store.data.docs[$0] }
        let topics = store.knowledge.topics
        let layout = AtlasLayout.cached(
            topics: topics.map(\.id),
            docs: docs.map { .init(id: $0.id, topicIds: $0.topicIds ?? []) },
            region: region, expanded: expandedIDs, nodeScale: small ? 0.6 : 1)
        let s = scale
        let c = CGPoint(x: region.midX, y: region.midY)
        let tf: (CGPoint) -> CGPoint = { p in
            CGPoint(x: (p.x - c.x) * s + c.x + pan.width, y: (p.y - c.y) * s + c.y + pan.height)
        }
        let counts = store.knowledge.cardCounts
        let perTopic = docs.reduce(into: [String: Int]()) { m, d in for t in d.topicIds ?? [] { m[t, default: 0] += 1 } }
        let citeIds = Set(store.knowledge.relations.flatMap { [$0.from, $0.to] })

        ZStack(alignment: .topLeading) {
            edges(docs: docs, layout: layout, tf: tf)
            ForEach(topics) { t in
                if let p = layout.topics[t.id] {
                    topicNode(t, count: perTopic[t.id] ?? 0)
                        .opacity(router.focusTopic != nil && router.focusTopic != t.id ? 0.35 : 1)
                        .position(tf(p))
                }
            }
            ForEach(layout.folds, id: \.topicId) { f in
                Button { onExpand(f.topicId) } label: {
                    Text("+\(f.hidden.count) more")
                        .font(.v3(small ? 9.5 : 11.5, weight: .semibold, upTo: .xxxLarge))
                        .padding(.horizontal, small ? 5 : 7).padding(.vertical, small ? 1 : 2)
                        .background(V3.cell, in: RoundedRectangle(cornerRadius: 6))
                        .shadow(color: .black.opacity(0.1), radius: 1.5, y: 1)
                }
                .buttonStyle(.plain)
                .v3TapArea(vertical: 12, horizontal: 6)
                .accessibilityLabel("Show \(f.hidden.count) more papers")
                .position(tf(f.point))
            }
            ForEach(docs) { d in
                if let p = layout.docs[d.id] {
                    let cards = counts[d.id] ?? 0
                    let dim = (router.focusTopic.map { !(d.topicIds ?? []).contains($0) } ?? false)
                        || (router.relation == .cite && !citeIds.contains(d.id))
                        || (router.relation == .notes && cards == 0)
                    docNode(d, on: router.selectedDoc == d.id, dim: dim, cards: cards)
                        .position(tf(p))
                }
            }
        }
    }

    // MARK: 连线（用 Path 而不是 Canvas：整层平移时不会被画布边界裁掉）

    private func edges(docs: [Doc], layout: AtlasLayout.Result, tf: (CGPoint) -> CGPoint) -> some View {
        let sel = router.selectedDoc
        let rel = router.relation
        var topicLines = Path(), topicOn = Path(), cite = Path(), citeOn = Path(), method = Path()
        var labels: [(id: String, text: String, at: CGPoint)] = []
        // 文献 → 主题：实线 1.4
        for d in docs {
            guard let p = layout.docs[d.id] else { continue }
            for tid in d.topicIds ?? [] {
                guard let t = layout.topics[tid] else { continue }
                var line = Path()
                line.move(to: tf(p)); line.addLine(to: tf(t))
                if d.id == sel { topicOn.addPath(line) } else { topicLines.addPath(line) }
            }
        }
        // 引用：虚线弧线，向上弯 60
        if rel != .method {
            for r in store.knowledge.relations {
                guard let a = layout.docs[r.from], let b = layout.docs[r.to] else { continue }
                let pa = tf(a), pb = tf(b)
                var line = Path()
                line.move(to: pa)
                line.addQuadCurve(to: pb, control: CGPoint(x: (pa.x + pb.x) / 2, y: (pa.y + pb.y) / 2 - 60))
                if r.from == sel || r.to == sel { citeOn.addPath(line) } else { cite.addPath(line) }
            }
        } else {
            // 同方法：绿色点线 2.4 + 方法名（只连可见节点）
            for (a, b, m) in AtlasMapView.methodPairs(docs.filter { layout.docs[$0.id] != nil }) {
                guard let p1 = layout.docs[a], let p2 = layout.docs[b] else { continue }
                let pa = tf(p1), pb = tf(p2)
                method.move(to: pa); method.addLine(to: pb)
                labels.append((a + "|" + b, m, CGPoint(x: (pa.x + pb.x) / 2 + 6, y: (pa.y + pb.y) / 2 - 12)))
            }
        }
        return ZStack(alignment: .topLeading) {
            topicLines.stroke(V3.label3, lineWidth: 1.4).opacity(rel == .cite || rel == .method ? 0.18 : 1)
            topicOn.stroke(V3.tint, lineWidth: 2.4)
            cite.stroke(V3.label3, style: StrokeStyle(lineWidth: 1.4, dash: [4, 4]))
            citeOn.stroke(V3.tint, style: StrokeStyle(lineWidth: 2.4, dash: [4, 4]))
            method.stroke(V3.green, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, dash: [1, 5]))
            ForEach(labels, id: \.id) { l in
                Text(l.text).font(.v3(11, weight: .semibold, upTo: .xxxLarge)).foregroundStyle(V3.green).fixedSize().position(l.at)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: 节点

    private func topicNode(_ t: Topic, count: Int) -> some View {
        Button {
            router.focusTopic = router.focusTopic == t.id ? nil : t.id
        } label: {
            HStack(spacing: small ? 5 : 8) {
                Text(t.name)
                Text("\(count)").font(.v3(small ? 9 : 12, weight: .semibold, upTo: .xxxLarge)).opacity(0.8)
            }
            .font(.v3(small ? 11.5 : 16, weight: .bold, upTo: .xxxLarge))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, small ? 11 : 20).padding(.vertical, small ? 6 : 12)
            .background(t.color, in: Capsule())
            .shadow(color: .black.opacity(0.18), radius: 12, y: 8)
            .v3TapArea(vertical: small ? 9 : 0)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "Topic, \(t.name), \(count) papers"))
    }

    private func docNode(_ d: Doc, on: Bool, dim: Bool, cards: Int) -> some View {
        let topicNames = store.topics(of: d).map(\.name).joined(separator: localizedListSeparator)
        return VStack(spacing: 5) {
            DocThumb(doc: d, width: small ? 24 : 38)
                .overlay(alignment: .topTrailing) {
                    if router.relation == .notes && cards > 0 {
                        Text("\(cards)").font(.v3(11, weight: .bold, upTo: .xxxLarge)).foregroundStyle(.white)
                            .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18)
                            .background(V3.tint, in: Capsule())
                            .offset(x: 6, y: -4)
                    }
                }
            Text(d.short)
                .font(.v3(small ? 9.5 : 11.5, weight: .semibold, upTo: .xxxLarge))
                .lineLimit(1)
                .foregroundStyle(on ? Color.white : V3.label)
                .padding(.horizontal, small ? 5 : 7).padding(.vertical, small ? 1 : 2)
                .background(on ? V3.tint : V3.cell, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .shadow(color: .black.opacity(0.1), radius: 1.5, y: 1)
        }
        .padding(4)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
        .scaleEffect(on ? 1.12 : 1)
        .opacity(dim ? 0.35 : 1)
        .onTapGesture(count: 2) { onFocus(d.id) }
        .onTapGesture {
            router.selectedDoc = d.id
            router.inboxOpen = false
        }
        // G-35（待确认）：长按进入现有「文献详情」
        .contextMenu {
            Button { router.openDetail(d.id) } label: { Label("Paper details", systemImage: "info.circle") }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Paper, \(d.title), \(d.year.map(String.init) ?? ""), in \(topicNames)"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { router.selectedDoc = d.id }
    }
}

extension AtlasMapView {
    static func methodPairs(_ docs: [Doc]) -> [(String, String, String)] {
        var out: [(String, String, String)] = []
        let withMethods = docs.filter { !($0.methods ?? []).isEmpty }
        for (i, a) in withMethods.enumerated() {
            for b in withMethods[(i + 1)...] {
                if let m = (a.methods ?? []).first(where: { (b.methods ?? []).contains($0) }) {
                    out.append((a.id, b.id, m))
                }
            }
        }
        return out
    }
}

/// iPad 地图底部 Dock（§4.2）：搜索、关系筛选、「+」
struct AtlasDock: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    var onSearch: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onSearch) { Image(systemName: "magnifyingglass") }
                .buttonStyle(V3IconButtonStyle(size: 36))
                .accessibilityLabel("Search")
            HStack(spacing: 0) {
                ForEach(RelationFilter.allCases) { r in
                    let on = router.relation == r
                    Button { router.relation = r } label: {
                        Text(r.title)
                            .font(.system(size: 14, weight: on ? .semibold : .medium))
                            .foregroundStyle(V3.label)
                            .padding(.horizontal, 16)
                            .frame(maxHeight: .infinity)
                            .background {
                                if on {
                                    RoundedRectangle(cornerRadius: 18, style: .continuous).fill(V3.segmentOn)
                                        .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .v3LargeContent(r.title, icon: "line.3.horizontal.decrease.circle")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(2)
            .frame(height: 40)
            .background(Color(red: 120 / 255, green: 120 / 255, blue: 128 / 255).opacity(0.14),
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            Button { store.toast(String(localized: "Zoom: pinch with two fingers. Double-tap a node to focus.")) } label: { Image(systemName: "plus") }
                .buttonStyle(V3IconButtonStyle(size: 36))
                .accessibilityLabel("Zoom")
        }
        .padding(.horizontal, 8)
        .frame(height: V3.Pad.dockHeight)
        .v3Glass(in: Capsule())
    }
}

/// T-X7 帧率探针：仅 DEBUG 且 FLIB_FPS=1 时，拖动结束后把平均帧率与最长帧写进日志
struct FrameProbe: ViewModifier {
    var active: Bool
    #if DEBUG
    @State private var meter = FrameMeter()
    func body(content: Content) -> some View {
        content.onChange(of: active) { _, on in if FrameMeter.enabled { on ? meter.start() : meter.stop() } }
    }
    #else
    func body(content: Content) -> some View { content }
    #endif
}

#if DEBUG
@MainActor
final class FrameMeter: NSObject {
    static let enabled = ProcessInfo.processInfo.environment["FLIB_FPS"] == "1"
    private var link: CADisplayLink?
    private var stamps: [CFTimeInterval] = []

    func start() {
        stamps = []
        link = CADisplayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func tick() { stamps.append(CACurrentMediaTime()) }

    func stop() {
        link?.invalidate()
        link = nil
        guard stamps.count > 5, let a = stamps.first, let b = stamps.last else { return }
        let gaps = zip(stamps.dropFirst(), stamps).map { $0 - $1 }
        let avg = Double(stamps.count - 1) / (b - a)
        let slow = gaps.filter { $0 > 0.025 }.count
        Logger(subsystem: "com.liaosong.fintechlibrary", category: "perf")
            .notice("FPS avg=\(avg, format: .fixed(precision: 1), privacy: .public) max_ms=\((gaps.max() ?? 0) * 1000, format: .fixed(precision: 1), privacy: .public) slow=\(slow, privacy: .public)/\(gaps.count, privacy: .public)")
    }
}
#endif
