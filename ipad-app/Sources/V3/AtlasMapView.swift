import SwiftUI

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
        let docs = store.data.order.compactMap { store.data.docs[$0] }
        let topics = store.knowledge.topics
        let layout = AtlasLayout.cached(
            topics: topics.map(\.id),
            docs: docs.map { .init(id: $0.id, topicIds: $0.topicIds ?? []) },
            region: region, expanded: expanded, nodeScale: small ? 0.6 : 1)
        let s = scale * pinch
        let off = CGSize(width: offset.width + drag.width, height: offset.height + drag.height)
        let c = CGPoint(x: region.midX, y: region.midY)
        let tf: (CGPoint) -> CGPoint = { p in
            CGPoint(x: (p.x - c.x) * s + c.x + off.width, y: (p.y - c.y) * s + c.y + off.height)
        }
        let focusDocs: Set<String>? = router.focusTopic.map { tid in Set(docs.filter { ($0.topicIds ?? []).contains(tid) }.map(\.id)) }
        let citeIds = Set(store.knowledge.relations.flatMap { [$0.from, $0.to] })

        ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle())
            edges(docs: docs, layout: layout, tf: tf)
            ForEach(topics) { t in
                if let p = layout.topics[t.id] {
                    topicNode(t, count: store.docs(inTopic: t.id).count)
                        .opacity(router.focusTopic != nil && router.focusTopic != t.id ? 0.35 : 1)
                        .position(tf(p))
                }
            }
            ForEach(layout.folds, id: \.topicId) { f in
                Button { expanded.insert(f.topicId) } label: {
                    Text("+\(f.hidden.count) 篇")
                        .font(.system(size: small ? 9.5 : 11.5, weight: .semibold))
                        .padding(.horizontal, small ? 5 : 7).padding(.vertical, small ? 1 : 2)
                        .background(V3.cell, in: RoundedRectangle(cornerRadius: 6))
                        .shadow(color: .black.opacity(0.1), radius: 1.5, y: 1)
                }
                .buttonStyle(.plain)
                .position(tf(f.point))
            }
            ForEach(docs) { d in
                if let p = layout.docs[d.id] {
                    let dim = (focusDocs.map { !$0.contains(d.id) } ?? false)
                        || (router.relation == .cite && !citeIds.contains(d.id))
                        || (router.relation == .notes && store.knowledge.cards(forDoc: d.id).isEmpty)
                    docNode(d, on: router.selectedDoc == d.id, dim: dim)
                        .position(tf(p))
                }
            }
        }
        .contentShape(Rectangle())
        .gesture(
            SimultaneousGesture(
                MagnifyGesture().updating($pinch) { v, st, _ in st = v.magnification }
                    .onEnded { v in scale = min(3, max(0.5, scale * v.magnification)) },
                DragGesture(minimumDistance: 8).updating($drag) { v, st, _ in st = v.translation }
                    .onEnded { v in offset.width += v.translation.width; offset.height += v.translation.height }
            )
        )
        .animation(.spring(duration: 0.3), value: router.selectedDoc)
        .animation(.easeInOut(duration: 0.25), value: router.focusTopic)
        .animation(.easeInOut(duration: 0.25), value: router.relation)
    }

    // MARK: 连线

    private func edges(docs: [Doc], layout: AtlasLayout.Result, tf: @escaping (CGPoint) -> CGPoint) -> some View {
        let sel = router.selectedDoc
        let rel = router.relation
        let relations = store.knowledge.relations
        let methodPairs: [(String, String, String)] = rel == .method ? Self.methodPairs(docs) : []
        return Canvas { ctx, _ in
            let base = V3.label3
            // 文献 → 主题：实线 1.4
            for d in docs {
                guard let p = layout.docs[d.id] else { continue }
                for tid in d.topicIds ?? [] {
                    guard let t = layout.topics[tid] else { continue }
                    var path = Path()
                    path.move(to: tf(p)); path.addLine(to: tf(t))
                    let on = d.id == sel
                    var c = ctx
                    if (rel == .cite || rel == .method) && !on { c.opacity = 0.18 }
                    c.stroke(path, with: .color(on ? V3.tint : base), lineWidth: on ? 2.4 : 1.4)
                }
            }
            // 引用：虚线弧线，向上弯 60
            if rel != .method {
                for r in relations {
                    guard let a = layout.docs[r.from], let b = layout.docs[r.to] else { continue }
                    let pa = tf(a), pb = tf(b)
                    var path = Path()
                    path.move(to: pa)
                    path.addQuadCurve(to: pb, control: CGPoint(x: (pa.x + pb.x) / 2, y: (pa.y + pb.y) / 2 - 60))
                    let on = r.from == sel || r.to == sel
                    ctx.stroke(path, with: .color(on ? V3.tint : base),
                               style: StrokeStyle(lineWidth: on ? 2.4 : 1.4, dash: on ? [] : [4, 4]))
                }
            }
            // 同方法：绿色点线 2.4 + 方法名
            for (a, b, m) in methodPairs {
                guard let p1 = layout.docs[a], let p2 = layout.docs[b] else { continue }
                let pa = tf(p1), pb = tf(p2)
                var path = Path()
                path.move(to: pa); path.addLine(to: pb)
                ctx.stroke(path, with: .color(V3.green), style: StrokeStyle(lineWidth: 2.4, lineCap: .round, dash: [1, 5]))
                ctx.draw(Text(m).font(.system(size: 11, weight: .semibold)).foregroundColor(V3.green),
                         at: CGPoint(x: (pa.x + pb.x) / 2 + 6, y: (pa.y + pb.y) / 2 - 6), anchor: .bottomLeading)
            }
        }
        .allowsHitTesting(false)
    }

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

    // MARK: 节点

    private func topicNode(_ t: Topic, count: Int) -> some View {
        Button {
            router.focusTopic = router.focusTopic == t.id ? nil : t.id
        } label: {
            HStack(spacing: small ? 5 : 8) {
                Text(t.name)
                Text("\(count)").font(.system(size: small ? 9 : 12, weight: .semibold)).opacity(0.8)
            }
            .font(.system(size: small ? 11.5 : 16, weight: .bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, small ? 11 : 20).padding(.vertical, small ? 6 : 12)
            .background(t.color, in: Capsule())
            .shadow(color: .black.opacity(0.18), radius: 12, y: 8)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "主题，\(t.name)，\(count) 篇"))
    }

    private func docNode(_ d: Doc, on: Bool, dim: Bool) -> some View {
        let cards = store.knowledge.cards(forDoc: d.id).count
        let topicNames = store.topics(of: d).map(\.name).joined(separator: "、")
        return VStack(spacing: 5) {
            DocThumb(doc: d, width: small ? 24 : 38)
                .overlay(alignment: .topTrailing) {
                    if router.relation == .notes && cards > 0 {
                        Text("\(cards)").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18)
                            .background(V3.tint, in: Capsule())
                            .offset(x: 6, y: -4)
                    }
                }
            Text(d.short)
                .font(.system(size: small ? 9.5 : 11.5, weight: .semibold))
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
        .onTapGesture(count: 2) { focus(on: d.id) }
        .onTapGesture {
            router.selectedDoc = d.id
            router.inboxOpen = false
        }
        // G-35（待确认）：长按进入现有「文献详情」
        .contextMenu {
            Button { router.openDetail(d.id) } label: { Label("文献详情", systemImage: "info.circle") }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "文献，\(d.title)，\(d.year.map(String.init) ?? "")，属于 \(topicNames)"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { router.selectedDoc = d.id }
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

/// iPad 地图底部 Dock（§4.2）：搜索、关系筛选、「+」
struct AtlasDock: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    var onSearch: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onSearch) { Image(systemName: "magnifyingglass") }
                .buttonStyle(V3IconButtonStyle(size: 36))
                .accessibilityLabel("搜索")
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
                                    RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(uiColor: .tertiarySystemBackground))
                                        .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(2)
            .frame(height: 40)
            .background(Color(red: 120 / 255, green: 120 / 255, blue: 128 / 255).opacity(0.14),
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            Button { store.toast(String(localized: "缩放：双指捏合；双击节点聚焦")) } label: { Image(systemName: "plus") }
                .buttonStyle(V3IconButtonStyle(size: 36))
                .accessibilityLabel("缩放")
        }
        .padding(.horizontal, 8)
        .frame(height: V3.Pad.dockHeight)
        .v3Glass(in: Capsule())
    }
}
