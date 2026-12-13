import SwiftUI

/// 检查器位置的玻璃面板：横屏右 14、上 46、宽 360、最高 860；竖屏移到底部（左右 14、底 96、最高 410）（§3.4、G-01）
struct InspectorSlot<Content: View>: View {
    var portrait: Bool
    var size: CGSize
    @ViewBuilder var content: Content

    var body: some View {
        let maxH: CGFloat = portrait ? 410 : min(860, size.height - V3.Pad.sideTop - 24)
        ScrollView {
            content.padding(18)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: portrait ? size.width - 28 : V3.Pad.inspectorWidth)
        .frame(maxHeight: maxH)
        .fixedSize(horizontal: false, vertical: true)
        .v3Panel()
        .padding(portrait ? EdgeInsets(top: 0, leading: 0, bottom: 96, trailing: 0)
                          : EdgeInsets(top: V3.Pad.sideTop, leading: 0, bottom: 0, trailing: 14))
        .frame(width: size.width, height: size.height,
               alignment: portrait ? .bottom : .topTrailing)
        .transition(.opacity)
    }
}

// MARK: - T-U4 待整理面板

struct PadInboxPanel: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router

    var body: some View {
        let items = store.pendingDocs
        let later = store.laterDocs
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("待整理 · \(items.count)").font(.headline)
                Spacer()
                Button { router.inboxOpen = false } label: { Image(systemName: "xmark") }
                    .buttonStyle(V3IconButtonStyle(size: 36, background: V3.fill3))
                    .accessibilityLabel("关闭待整理")
            }
            Text("新导入的文献已由 AI 文献管理员编目，确认归档位置即可。")
                .font(.footnote).foregroundStyle(V3.label2).padding(.top, 4).padding(.bottom, 8)
            if items.isEmpty {
                Label("全部整理完毕", systemImage: "checkmark.circle.fill")
                    .font(.subheadline).foregroundStyle(V3.label2)
                    .frame(maxWidth: .infinity).padding(.vertical, 30)
            } else {
                ForEach(items) { doc in
                    InboxSuggestionCard(doc: doc).padding(.top, 10)
                }
            }
            if !later.isEmpty {
                Divider().padding(.top, 14)
                VStack(alignment: .leading, spacing: 0) {
                    Text("稍后再看 · \(later.count)").font(.footnote.weight(.semibold)).foregroundStyle(V3.label2)
                    ForEach(later) { doc in
                        HStack(spacing: 10) {
                            DocThumb(doc: doc, width: 24)
                            Text(doc.short).font(.system(size: 14)).lineLimit(1)
                            Spacer()
                            Button("移回") { store.setTriage(doc.id, .pending) }
                                .font(.footnote.weight(.semibold)).foregroundStyle(V3.tint)
                        }
                        .padding(.vertical, 7)
                    }
                    Text("「稍后」的文献不计入待整理数量，可随时移回。").font(.caption).foregroundStyle(V3.label3)
                }
                .padding(.top, 10)
            }
        }
        .animation(.spring(duration: 0.35), value: items.map(\.id))
        .onAppear { store.analyzeUnsuggestedPending() }
    }
}

struct InboxSuggestionCard: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    let doc: Doc
    @State private var picking = false

    var body: some View {
        let state = store.aiState(doc)
        let chosen = router.chosenTopic[doc.id]
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                DocThumb(doc: doc, width: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(doc.title).font(.system(size: 14.5, weight: .semibold, design: .serif)).lineSpacing(1)
                    Text(doc.short).font(.caption).foregroundStyle(V3.label2)
                }
            }
            switch state {
            case .loading:
                VStack(alignment: .leading, spacing: 0) {
                    Label("AI 文献管理员正在编目…", systemImage: "sparkles").font(.footnote).foregroundStyle(V3.label2)
                    Shimmer(lines: 2)
                }
                .padding(.top, 10)
            case .error, .nokey, .none:
                Group {
                    if case .error(let msg) = state {
                        AIFailLine(action: String(localized: "编目"), message: msg) {
                            Task { await AIService.analyzeBatch(ids: [doc.id], store: store) }
                        }
                    } else if case .nokey = state {
                        AIKeyLine(action: String(localized: "生成归档建议"))
                    }
                }
                .padding(.top, 10)
                HStack(spacing: 8) {
                    smallButton("手动选主题…") { picking = true }
                        .popover(isPresented: $picking) { picker(chosen: chosen) }
                    smallButton("稍后") { store.setTriage(doc.id, .later) }
                }
                .padding(.top, 8)
            case .ready:
                if let s = store.suggestion(for: doc, chosen: chosen) {
                    VStack(alignment: .leading, spacing: 2) {
                        (Text(Image(systemName: "sparkles")) + Text(" 建议归入 ") + Text(s.name).bold().foregroundColor(s.color)
                         + Text(s.manual ? " · 手动选择" : " · 置信度 \(doc.triage?.confidence ?? 0)%"))
                        if s.manual {
                            Text("你选择了其他主题，接受后按你的选择归档").foregroundStyle(V3.label2)
                        } else if let reason = doc.triage?.reason {
                            Text("理由：\(reason)").foregroundStyle(V3.label2)
                        }
                    }
                    .font(.footnote)
                    .padding(.top, 10).padding(.bottom, 8)
                }
                HStack(spacing: 8) {
                    Button { accept() } label: { Label("接受", systemImage: "checkmark") }
                        .buttonStyle(V3ButtonStyle(filled: true, small: true))
                    smallButton("换主题…") { picking = true }
                        .popover(isPresented: $picking) { picker(chosen: chosen) }
                    smallButton("稍后") { store.setTriage(doc.id, .later) }
                }
            }
        }
        .padding(12)
        .background(V3.tintSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .transition(.asymmetric(insertion: .opacity, removal: .move(edge: .trailing).combined(with: .opacity)))
    }

    private func accept() {
        if store.acceptTriage(doc.id, chosen: router.chosenTopic[doc.id]) == nil {
            picking = true
        } else {
            router.chosenTopic[doc.id] = nil
        }
    }

    private func picker(chosen: String?) -> some View {
        TopicPickerContent(current: chosen ?? doc.triage?.suggestedTopicId) { tid in
            router.chosenTopic[doc.id] = tid
            // 没有 AI 建议时（失败 / 无 Key），手动选主题即直接归档
            if case .ready = store.aiState(doc) { return }
            store.acceptTriage(doc.id, chosen: tid)
            router.chosenTopic[doc.id] = nil
        }
        .environment(store)
    }

    private func smallButton(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title) }.buttonStyle(V3ButtonStyle(small: true))
    }
}

// MARK: - T-U3 地图检查器

struct PadInspector: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    let doc: Doc
    var portrait: Bool

    var body: some View {
        if portrait {
            HStack(alignment: .top, spacing: 22) {
                head.frame(maxWidth: .infinity, alignment: .leading)
                details.frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            VStack(alignment: .leading, spacing: 0) { head; details }
        }
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                DocThumb(doc: doc, width: 70, colorBand: true)
                VStack(alignment: .leading, spacing: 3) {
                    Text([doc.venue, doc.year.map(String.init) ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(V3.label2)
                    Text(doc.title).font(.system(size: 18, weight: .semibold, design: .serif)).lineSpacing(1)
                }
            }
            if store.aiAnalyzing.contains(doc.id) || doc.tldr != nil {
                VStack(alignment: .leading, spacing: 6) {
                    AIBadge(text: "一句话")
                    if let t = doc.tldr {
                        Text(t).font(.subheadline).lineSpacing(3)
                    } else {
                        Shimmer(lines: 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(V3.fill4, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.top, 14)
            }
        }
    }

    private var details: some View {
        let cites = store.knowledge.cites(doc.id).compactMap { store.data.docs[$0] }
        let citedBy = store.knowledge.citedBy(doc.id).compactMap { store.data.docs[$0] }
        let cards = store.knowledge.cards(forDoc: doc.id).sorted { $0.updatedAt > $1.updatedAt }
        return VStack(alignment: .leading, spacing: 0) {
            Text("关系").font(.footnote.weight(.semibold)).foregroundStyle(V3.label2).padding(.top, 14).padding(.bottom, 4)
            ForEach(cites) { d in
                relRow { Image(systemName: "arrow.up"); Text("引用 ") + Text(d.short).bold() }
                    .onTapGesture { router.selectedDoc = d.id }
            }
            ForEach(citedBy) { d in
                relRow { Image(systemName: "arrow.down"); Text("被 ") + Text(d.short).bold() + Text(" 引用") }
                    .onTapGesture { router.selectedDoc = d.id }
            }
            ForEach(store.topics(of: doc)) { t in
                relRow { TopicDot(color: t.color, size: 8); Text("属于主题 ") + Text(t.name).bold() }
            }
            Text("我的知识卡 · \(cards.count)").font(.footnote.weight(.semibold)).foregroundStyle(V3.label2)
                .padding(.top, 12).padding(.bottom, 6)
            if let c = cards.first {
                VStack(alignment: .leading, spacing: 8) {
                    Text(c.text).font(.system(size: 14.5)).lineSpacing(2)
                    Label(cardFrom(c), systemImage: "link").font(.system(size: 11.5)).foregroundStyle(V3.label2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 14)
                .background(V3.fill4, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                Text("还没有知识卡。在读写分屏里把段落拖到右侧即可创建。").font(.subheadline).foregroundStyle(V3.label2)
            }
            HStack(spacing: 8) {
                Button { router.read(doc.id) } label: { Label("阅读", systemImage: "book").frame(maxWidth: .infinity) }
                    .buttonStyle(V3ButtonStyle(filled: true))
                Button { router.ask(about: doc.id) } label: { Label("问它", systemImage: "bubble.left") }
                    .buttonStyle(V3ButtonStyle())
            }
            .padding(.top, 14)
        }
    }

    private func relRow<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 10) { content() }
            .font(.system(size: 14))
            .padding(.vertical, 7)
            .contentShape(Rectangle())
    }

    private func cardFrom(_ c: KnowledgeCard) -> String {
        var parts: [String] = []
        if let p = c.source?.page { parts.append(String(localized: "第 \(p) 页")) }
        let refs = c.docRefs.filter { $0 != doc.id }.compactMap { store.data.docs[$0]?.short }
        if !refs.isEmpty { parts.append(String(localized: "关联 \(refs.joined(separator: "、"))")) }
        return parts.joined(separator: " · ")
    }
}
