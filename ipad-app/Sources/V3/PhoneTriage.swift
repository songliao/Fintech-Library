import SwiftUI

/// T-U5 iPhone 待整理卡堆（§4.3、G-08、G-09、G-30、G-32）
struct PhoneTriageView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showMenu = false
    @State private var drag: CGSize = .zero
    @State private var fly: Fly?
    @State private var pickingFor: String?

    enum Fly { case right, left }

    var body: some View {
        let empty = store.data.order.isEmpty
        let queue = store.pendingDocs
        GeometryReader { geo in
            let stackHeight = min(520, max(360, geo.size.height - 58 - 78 - 8 - 22 - 64 - 120))
            VStack(alignment: .leading, spacing: 0) {
                header(empty: empty, count: queue.count)
                ZStack {
                    if empty {
                        emptyCard
                    } else if queue.isEmpty {
                        doneCard
                    } else {
                        let visible = Array(queue.prefix(3))
                        ForEach(Array(visible.enumerated().reversed()), id: \.element.id) { depth, doc in
                            card(doc, depth: depth)
                        }
                    }
                }
                .frame(height: stackHeight)
                .padding(.horizontal, 18)
                .padding(.top, 8)

                if !empty, let top = queue.first {
                    HStack(spacing: 22) {
                        roundButton("clock", color: V3.orange, label: "稍后") { later(top) }
                        roundButton("book", color: V3.tint, label: "阅读") { router.read(top.id) }
                        roundButton("checkmark", color: V3.green, label: "接受") { accept(top) }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 22)
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 58)
        }
        .background(V3.canvas.ignoresSafeArea())
        .ignoresSafeArea(edges: .top)
        .onAppear { store.analyzeUnsuggestedPending() }
    }

    private func header(empty: Bool, count: Int) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                Text("AI 已编目 · 待你确认").font(.footnote).foregroundStyle(V3.label2)
                HStack(spacing: 8) {
                    Text("待整理")
                    if !empty { Text("\(count)").foregroundStyle(V3.tint) }
                }
                .font(.system(size: 34, weight: .bold))
            }
            Spacer()
            Button { router.phoneMap = true } label: { Image(systemName: "point.3.connected.trianglepath.dotted") }
                .buttonStyle(V3IconButtonStyle(glass: true))
                .accessibilityLabel("知识地图")
        }
        .padding(.horizontal, 20)
    }

    // MARK: 卡片

    @ViewBuilder
    private func card(_ doc: Doc, depth: Int) -> some View {
        let isTop = depth == 0
        cardBody(doc, isTop: isTop)
            .overlay(alignment: fly == .left ? .topLeading : .topTrailing) {
                if isTop, let fly { stamp(fly) }
            }
            .scaleEffect(depth == 1 ? 0.95 : depth == 2 ? 0.9 : 1)
            .offset(y: depth == 1 ? 16 : depth == 2 ? 30 : 0)
            .opacity(depth == 1 ? 0.7 : depth == 2 ? 0.4 : 1)
            .offset(isTop ? topOffset : .zero)
            .rotationEffect(.degrees(isTop ? topRotation : 0))
            .opacity(isTop && fly != nil ? 0 : 1)
            .allowsHitTesting(isTop)
            .simultaneousGesture(swipe(doc), including: isTop ? .all : .subviews)
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: Text("接受")) { accept(doc) }
            .accessibilityAction(named: Text("稍后")) { later(doc) }
            .accessibilityAction(named: Text("阅读")) { router.read(doc.id) }
            .zIndex(Double(3 - depth))
    }

    private var topOffset: CGSize {
        switch fly {
        case .right: return CGSize(width: 460, height: 0)
        case .left: return CGSize(width: -460, height: 0)
        case nil: return drag
        }
    }

    private var topRotation: Double {
        switch fly {
        case .right: return 14
        case .left: return -14
        case nil: return Double(drag.width / 24)
        }
    }

    private func cardBody(_ doc: Doc, isTop: Bool) -> some View {
        let state = store.aiState(doc)
        let chosen = router.chosenTopic[doc.id]
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                DocThumb(doc: doc, width: 84, colorBand: true)
                VStack(alignment: .leading, spacing: 4) {
                    Text([DocType(rawValue: doc.type)?.label ?? doc.type, doc.venue].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(V3.label2)
                    Text(doc.title).font(.system(size: 19, weight: .semibold, design: .serif)).lineSpacing(1).lineLimit(4)
                    Text([doc.authors.joined(separator: "，"), doc.year.map(String.init) ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.footnote).foregroundStyle(V3.label2).lineLimit(2)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                AIBadge(text: "AI 速览")
                switch state {
                case .loading:
                    Shimmer(lines: 3)
                case .error(let msg):
                    AIFailLine(action: String(localized: "编目"), message: msg) {
                        Task { await AIService.analyzeBatch(ids: [doc.id], store: store) }
                    }
                    .padding(.top, 2)
                case .nokey:
                    AIKeyLine(action: String(localized: "生成速览")).padding(.top, 2)
                case .ready, .none:
                    Text(doc.tldr ?? doc.abstractZh ?? "").font(.subheadline).lineSpacing(3).lineLimit(6)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(V3.fill4, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.top, 16)
            Spacer(minLength: 12)
            Button { pickingFor = doc.id } label: {
                VStack(alignment: .leading, spacing: 3) {
                    suggestionLine(doc, state: state, chosen: chosen)
                    Text("右滑接受 · 左滑稍后 · 上滑立即阅读").font(.caption).foregroundStyle(V3.label2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(V3.tintSoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .popover(isPresented: Binding(get: { pickingFor == doc.id && isTop }, set: { if !$0 { pickingFor = nil } })) {
                TopicPickerContent(current: chosen ?? doc.triage?.suggestedTopicId) { tid in
                    router.chosenTopic[doc.id] = tid
                }
                .environment(store)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(V3.cell, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 20, y: 14)
    }

    @ViewBuilder
    private func suggestionLine(_ doc: Doc, state: DocAIState, chosen: String?) -> some View {
        let s = store.suggestion(for: doc, chosen: chosen)
        if let s, chosen != nil || { if case .ready = state { return true } else { return false } }() {
            (Text(Image(systemName: "folder")) + Text(" 建议归入 ") + Text(s.name).bold().foregroundColor(s.color)
             + Text(s.manual ? " · 手动选择 " : " · \(doc.triage?.confidence ?? 0)% ") + Text("›").foregroundColor(V3.label2))
                .font(.footnote).foregroundStyle(V3.label)
        } else {
            (Text(Image(systemName: "folder")) + Text(" 选择主题 ") + Text("›").foregroundColor(V3.label2))
                .font(.footnote).foregroundStyle(V3.label)
        }
    }

    private func stamp(_ f: Fly) -> some View {
        Text(f == .right ? "已归档" : "稍后")
            .font(.system(size: 18, weight: .heavy))
            .foregroundStyle(f == .right ? V3.green : V3.orange)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(f == .right ? V3.green : V3.orange, lineWidth: 3))
            .rotationEffect(.degrees(f == .right ? 10 : -10))
            .padding(f == .right ? .trailing : .leading, 22)
            .padding(.top, 26)
    }

    // MARK: 手势与动作

    private func swipe(_ doc: Doc) -> some Gesture {
        DragGesture()
            .onChanged { v in if fly == nil { drag = v.translation } }
            .onEnded { v in
                let t = v.translation
                if t.width > 110 {
                    accept(doc)
                } else if t.width < -110 {
                    later(doc)
                } else if t.height < -110 && abs(t.width) < 80 {
                    withAnimation(.spring(duration: 0.3)) { drag = .zero }
                    router.read(doc.id)
                } else {
                    withAnimation(.spring(duration: 0.3)) { drag = .zero }
                }
            }
    }

    private func accept(_ doc: Doc) {
        let chosen = router.chosenTopic[doc.id]
        guard store.suggestion(for: doc, chosen: chosen) != nil else {
            // 没有可用主题：弹出换主题菜单（G-08）
            withAnimation(.spring(duration: 0.3)) { drag = .zero }
            pickingFor = doc.id
            return
        }
        flyOut(.right) {
            if store.acceptTriage(doc.id, chosen: chosen) != nil {
                router.chosenTopic[doc.id] = nil
                router.filedThisSession += 1
            }
        }
    }

    private func later(_ doc: Doc) {
        flyOut(.left) { store.setTriage(doc.id, .later) }
    }

    /// 飞出 0.45 秒后再提交（下一张随之上来）；「减少动态效果」时直接提交
    private func flyOut(_ f: Fly, commit: @escaping () -> Void) {
        if reduceMotion {
            drag = .zero
            commit()
            return
        }
        withAnimation(.timingCurve(0.2, 0.9, 0.3, 1, duration: 0.45)) { fly = f }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            commit()
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) {
                fly = nil
                drag = .zero
            }
        }
    }

    private func roundButton(_ icon: String, color: Color, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 26))
                .foregroundStyle(color)
                .frame(width: 64, height: 64)
                .v3Glass(in: Circle(), interactive: true)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: 空态 / 清空态

    private var emptyCard: some View {
        VStack(spacing: 0) {
            Image(systemName: "tray").font(.system(size: 54)).foregroundStyle(V3.tint)
            Text("还没有文献").font(.title3.weight(.semibold)).padding(.top, 10)
            Text("导入 PDF 或粘贴链接，AI 会自动编目并建议主题。").font(.subheadline).foregroundStyle(V3.label2)
                .multilineTextAlignment(.center).padding(.top, 6).padding(.bottom, 16)
            Button { showMenu = true } label: { Label("导入文献", systemImage: "plus") }
                .buttonStyle(V3ButtonStyle(filled: true))
                .popover(isPresented: $showMenu) { ImportMenuContent().environment(router) }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(V3.cell, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 20, y: 14)
    }

    private var doneCard: some View {
        let laterCount = store.laterDocs.count
        return VStack(spacing: 0) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 54)).foregroundStyle(V3.green)
            Text("收件箱清空").font(.title3.weight(.semibold)).padding(.top, 10)
            Text("\(router.filedThisSession) 篇文献已归入主题，知识地图已更新").font(.subheadline).foregroundStyle(V3.label2)
                .multilineTextAlignment(.center).padding(.top, 6)
            if laterCount > 0 {
                HStack(spacing: 0) {
                    Text("稍后再看 \(laterCount) 篇 · ")
                    Button("全部移回") {
                        for d in store.laterDocs { store.setTriage(d.id, .pending) }
                    }
                    .fontWeight(.semibold).foregroundStyle(V3.tint)
                }
                .font(.footnote).foregroundStyle(V3.label2).padding(.top, 14)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(V3.cell, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 20, y: 14)
    }
}

/// G-04 iPhone 简化知识地图：同一张图按屏宽缩放，点节点在底部 300pt 玻璃表单里显示文献
struct PhoneMapShell: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router

    var body: some View {
        GeometryReader { outer in
            let topInset = outer.safeAreaInsets.top
            GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack(alignment: .top) {
                DotCanvas()
                AtlasMapView(region: CGRect(x: 24, y: topInset + 70, width: w - 48, height: h - topInset - 70 - 300 - 30), small: true)
                HStack {
                    Button { router.phoneMap = false } label: { Image(systemName: "chevron.backward") }
                        .buttonStyle(V3IconButtonStyle(glass: true))
                        .accessibilityLabel("返回")
                    Spacer()
                    Text("知识地图").font(.system(size: 15, weight: .semibold))
                        .padding(.horizontal, 16).frame(height: 40)
                        .v3Glass(in: Capsule())
                    Spacer()
                    Button { store.toast(String(localized: "双指捏合缩放，拖动平移")) } label: { Image(systemName: "plus") }
                        .buttonStyle(V3IconButtonStyle(glass: true))
                        .accessibilityLabel("缩放")
                }
                .padding(.horizontal, 12)
                .padding(.top, topInset + 8)
                if let id = router.selectedDoc, let doc = store.data.docs[id] {
                    sheet(doc)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            .overlay(alignment: .bottom) {
                ToastStack(toasts: store.toasts).padding(.bottom, 300)
            }
            }
            .ignoresSafeArea()
        }
        .onAppear {
            if router.selectedDoc.flatMap({ store.data.docs[$0] }) == nil {
                router.selectedDoc = store.data.order.first
            }
        }
    }

    private func sheet(_ doc: Doc) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Capsule().fill(V3.label3).frame(width: 38, height: 5).frame(maxWidth: .infinity).padding(.bottom, 10)
            HStack(alignment: .top, spacing: 12) {
                DocThumb(doc: doc, width: 52, colorBand: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text([doc.venue, doc.year.map(String.init) ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(V3.label2)
                    Text(doc.title).font(.system(size: 16.5, weight: .semibold, design: .serif)).lineLimit(3)
                }
            }
            if let t = doc.tldr {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    AIBadge(text: "一句话")
                    Text(t).font(.subheadline).lineSpacing(2).lineLimit(3)
                }
                .padding(.top, 12)
            }
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                Button {
                    router.phoneMap = false
                    router.read(doc.id)
                } label: { Label("阅读", systemImage: "book").frame(maxWidth: .infinity) }
                    .buttonStyle(V3ButtonStyle(filled: true))
                Button {
                    router.phoneMap = false
                    router.askDoc = doc.id
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 420_000_000)
                        router.phoneAsk = true
                    }
                } label: { Label("问它", systemImage: "bubble.left") }
                    .buttonStyle(V3ButtonStyle())
            }
        }
        .padding(.horizontal, 22).padding(.top, 10).padding(.bottom, 34)
        .frame(height: 300)
        .v3Glass(in: UnevenRoundedRectangle(topLeadingRadius: 38, bottomLeadingRadius: 50, bottomTrailingRadius: 50, topTrailingRadius: 38, style: .continuous))
        .padding(6)
    }
}
