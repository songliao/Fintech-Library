import SwiftUI

/// 知识卡（§4.4 右栏：摘录卡 / 概念卡 / 问题卡）
struct KnowledgeCardView: View {
    @Environment(LibraryStore.self) private var store
    let card: KnowledgeCard
    var isNew = false
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch card.kind {
            case .excerpt:
                Text("“\(card.source?.quote ?? card.text)”")
                    .font(.system(size: 14, design: .serif)).foregroundStyle(V3.label2)
                gloss.padding(.top, 8)
                from(icon: "link", excerptSource)
            case .concept:
                let (name, desc) = Self.splitConcept(card.text)
                (Text("概念：").bold() + Text(name).bold())
                if !desc.isEmpty {
                    Text(desc).foregroundStyle(V3.label2).padding(.top, 6)
                }
                from(icon: "link", appearsIn)
            case .question:
                (Text("问题：").bold() + Text(card.text.isEmpty ? String(localized: "（待补充）") : card.text))
                from(icon: "clock", questionOrigin)
            }
        }
        .font(.system(size: 14.5))
        .lineSpacing(2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background(V3.cell, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            if isNew { RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(V3.tint, lineWidth: 2) }
        }
        .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
        .offset(x: isNew && !appeared && !reduceMotion ? -120 : 0)
        .scaleEffect(isNew && !appeared && !reduceMotion ? 0.9 : 1)
        .opacity(isNew && !appeared && !reduceMotion ? 0 : 1)
        .onAppear {
            guard isNew else { return }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.65)) { appeared = true }
        }
    }

    @ViewBuilder
    private var gloss: some View {
        if store.glossState.running.contains(card.id) {
            VStack(alignment: .leading, spacing: 0) {
                (Text(Image(systemName: "sparkles")) + Text(" 正在生成解读…").foregroundColor(V3.label2))
                Shimmer(lines: 1)
            }
        } else if let g = card.aiGloss {
            Text(Image(systemName: "sparkles")) + Text(" \(g)")
        } else if let err = store.glossState.failed[card.id] {
            if case AIError.noToken = err {
                AIKeyLine(action: String(localized: "生成解读"))
            } else {
                AIFailLine(action: String(localized: "解读生成"), message: err.localizedDescription) {
                    store.glossCard(card.id, section: nil)
                }
            }
        }
    }

    private func from(icon: String, _ text: Text) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
            text
        }
        .font(.system(size: 11.5))
        .foregroundStyle(V3.label2)
        .padding(.top, 8)
    }

    private var excerptSource: Text {
        var t = Text(card.source.flatMap { store.data.docs[$0.docId]?.short } ?? "")
        if let p = card.source?.page { t = t + Text(" · 第 \(p) 页") }
        if let tag = card.tags.first { t = t + Text(" · ") + Text("#\(tag)").foregroundColor(V3.tint) }
        if card.sourceDeleted == true { t = t + Text(" · ") + Text("原文已删除").foregroundColor(V3.red) }
        return t
    }

    private var appearsIn: Text {
        let shorts = card.docRefs.compactMap { store.data.docs[$0]?.short }
        return shorts.isEmpty ? Text("手动创建") : Text("出现在 \(shorts.joined(separator: "、"))")
    }

    private var questionOrigin: Text {
        if let d = (card.source?.docId ?? card.docRefs.first).flatMap({ store.data.docs[$0] }) {
            return Text("待办 · 来自 \(d.short) 批注")
        }
        return Text("待办 · 手动创建")
    }

    /// 概念卡内容「名称：释义」
    static func splitConcept(_ text: String) -> (String, String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = t.range(of: "：") ?? t.range(of: ": ") {
            return (String(t[..<r.lowerBound]), String(t[r.upperBound...]).trimmingCharacters(in: .whitespaces))
        }
        return (t.isEmpty ? String(localized: "（待补充）") : t, "")
    }
}

/// 右栏：主题笔记（§4.4、G-14、G-16）
struct NotesColumn: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    let docId: String
    @Binding var topicId: String?
    var justCaptured: String?
    @State private var switching = false
    @State private var adding = false
    @State private var editing: KnowledgeCard?
    @State private var droppedHover = false
    var onDropText: (String) -> Void

    var body: some View {
        let topic = store.knowledge.topic(topicId)
        let cards = (topicId.map { store.knowledge.cards(forTopic: $0) } ?? store.knowledge.cards(forDoc: docId))
            .sorted { $0.createdAt > $1.createdAt }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Button { switching = true } label: {
                        HStack(spacing: 8) {
                            TopicDot(color: topic?.color ?? V3.label3)
                            Text("\(topic?.name ?? String(localized: "未归档")) · 主题笔记").font(.headline).lineLimit(1)
                            Image(systemName: "chevron.down").font(.footnote).foregroundStyle(V3.label2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("切换主题笔记")
                    .popover(isPresented: $switching) {
                        TopicPickerContent(title: "切换主题笔记", current: topicId, allowNew: false) { topicId = $0 }
                            .environment(store)
                    }
                    Button { adding = true } label: { Image(systemName: "plus").font(.system(size: 15)) }
                        .foregroundStyle(V3.label)
                        .frame(width: 30, height: 30)
                        .background(V3.fill3, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                        .accessibilityLabel("新建知识卡")
                        .popover(isPresented: $adding) { addMenu }
                }
                .frame(height: 22)
                Text("拖入段落自动生成知识卡：原句 + AI 一句话解读 + 来源页码")
                    .font(.footnote).foregroundStyle(V3.label2).padding(.top, 4).padding(.bottom, 14)
                LazyVStack(spacing: 10) {
                    ForEach(cards) { c in
                        KnowledgeCardView(card: c, isNew: c.id == justCaptured)
                            .onTapGesture { editing = c }
                            .accessibilityAddTraits(.isButton)
                    }
                }
            }
            .padding(.horizontal, 24).padding(.top, 60).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(droppedHover ? V3.tintSoft : V3.bg2)
        .dropDestination(for: String.self) { items, _ in
            guard let s = items.first else { return false }
            onDropText(s)
            return true
        } isTargeted: { droppedHover = $0 }
        .sheet(item: $editing) { c in
            CardEditorSheet(card: c, isNew: !store.knowledge.cards.contains { $0.id == c.id }).environment(store).environment(router)
        }
    }

    private var addMenu: some View {
        VStack(alignment: .leading, spacing: 0) {
            addRow("link", "新建概念卡", .concept)
            addRow("clock", "新建问题卡", .question)
            Text("摘录卡请从左侧拖入段落创建。").font(.caption).foregroundStyle(V3.label2)
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 6)
        }
        .padding(.vertical, 6)
        .frame(width: 250)
        .presentationCompactAdaptation(.popover)
    }

    private func addRow(_ icon: String, _ title: LocalizedStringKey, _ kind: CardKind) -> some View {
        Button {
            adding = false
            let c = KnowledgeCard(kind: kind, topicId: topicId, text: "", docRefs: [docId])
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 350_000_000)
                editing = c
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 18)).foregroundStyle(V3.label2).frame(width: 22)
                Text(title).foregroundStyle(V3.label)
                Spacer()
            }
            .font(.system(size: 15))
            .padding(.horizontal, 16).frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// G-14 知识卡编辑表单
struct CardEditorSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State var card: KnowledgeCard
    var isNew: Bool
    @State private var pickingTopic = false

    init(card: KnowledgeCard, isNew: Bool) {
        _card = State(initialValue: card)
        self.isNew = isNew
    }

    private var exists: Bool { store.knowledge.cards.contains { $0.id == card.id } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("类型", selection: $card.kind) {
                        Text("摘录").tag(CardKind.excerpt)
                        Text("概念").tag(CardKind.concept)
                        Text("问题").tag(CardKind.question)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                Section {
                    TextField(placeholder, text: $card.text, axis: .vertical)
                        .lineLimit(4...10)
                }
                Section("主题") {
                    Button { pickingTopic = true } label: {
                        HStack {
                            let t = store.knowledge.topic(card.topicId)
                            TopicDot(color: t?.color ?? V3.label3)
                            Text(t?.name ?? String(localized: "未归档")).foregroundStyle(V3.label)
                            Spacer()
                            Text("›").foregroundStyle(V3.label2)
                        }
                    }
                    .popover(isPresented: $pickingTopic) {
                        TopicPickerContent(current: card.topicId, allowNew: false) { card.topicId = $0 }.environment(store)
                    }
                }
                Section("关联文献") {
                    HStack {
                        ForEach(card.docRefs, id: \.self) { id in
                            Text(store.data.docs[id]?.short ?? id)
                                .font(.system(size: 13, weight: .medium))
                                .padding(.horizontal, 11).frame(height: 28)
                                .background(V3.fill3, in: Capsule())
                        }
                        Spacer()
                        Menu {
                            ForEach(store.data.order.filter { !card.docRefs.contains($0) }, id: \.self) { id in
                                Button(store.data.docs[id]?.short ?? id) { card.docRefs.append(id) }
                            }
                        } label: { Text("＋ 添加").foregroundStyle(V3.tint) }
                    }
                }
                if card.kind == .excerpt, let src = card.source {
                    Section("来源") {
                        HStack {
                            Text("\(store.data.docs[src.docId]?.short ?? src.docId) 第 \(src.page ?? 1) 页")
                            Spacer()
                            Button("回到原文 ›") {
                                dismiss()
                                router.openPDF(src.docId, page: src.page ?? 1)
                            }
                            .foregroundStyle(V3.tint)
                        }
                    }
                }
                if exists {
                    Section {
                        Button(role: .destructive) { delete() } label: {
                            Text("删除知识卡").frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "新建知识卡" : "编辑知识卡")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        store.knowledge.upsertCard(card)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.large])
    }

    private var placeholder: LocalizedStringKey {
        switch card.kind {
        case .concept: return "概念名称与释义"
        case .question: return "想弄清楚的问题"
        case .excerpt: return "摘录原句"
        }
    }

    private func delete() {
        let snapshot = card
        store.knowledge.deleteCard(card.id)
        dismiss()
        store.toast(String(localized: "已删除知识卡"), kind: .danger, undo: { [store] in
            store.knowledge.upsertCard(snapshot)
        })
    }
}
