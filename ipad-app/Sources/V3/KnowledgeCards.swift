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
                    .font(.v3(14, design: .serif)).foregroundStyle(V3.label2)
                gloss.padding(.top, 12)
                from(icon: "link", excerptSource)
            case .concept:
                let (name, desc) = Self.splitConcept(card.text)
                (Text("Concept: ").bold() + Text(name).bold())
                if !desc.isEmpty {
                    Text(desc).foregroundStyle(V3.label2).padding(.top, 10)
                }
                from(icon: "link", appearsIn)
            case .question:
                (Text("Question: ").bold() + Text(card.text.isEmpty ? String(localized: "(to be filled in)") : card.text))
                from(icon: "clock", questionOrigin)
            }
        }
        .font(.v3(14.5))
        // 原型行高 1.55：行间 5，首尾各补 2.5
        .lineSpacing(5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 16.5)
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
                (Text(Image(systemName: "sparkles")) + Text(" Generating note…").foregroundColor(V3.label2))
                Shimmer(lines: 1)
            }
        } else if let g = card.aiGloss {
            Text(Image(systemName: "sparkles")) + Text(" \(g)")
        } else if let err = store.glossState.failed[card.id] {
            if case AIError.noToken = err {
                AIKeyLine(action: String(localized: "Card note"))
            } else {
                AIFailLine(action: String(localized: "Card note generation"), message: err.localizedDescription) {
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
        .font(.v3(11.5))
        .foregroundStyle(V3.label2)
        .padding(.top, 11)
    }

    private var excerptSource: Text {
        var t = Text(card.source.flatMap { store.data.docs[$0.docId]?.short } ?? "")
        if let p = card.source?.page { t = t + Text(" · p. \(p)") }
        if let tag = card.tags.first { t = t + Text(" · ") + Text("#\(tag)").foregroundColor(V3.tint) }
        if card.sourceDeleted == true { t = t + Text(" · ") + Text("Source deleted").foregroundColor(V3.red) }
        return t
    }

    private var appearsIn: Text {
        let shorts = card.docRefs.compactMap { store.data.docs[$0]?.short }
        return shorts.isEmpty ? Text("Created by hand") : Text("Appears in \(shorts.joined(separator: localizedListSeparator))")
    }

    private var questionOrigin: Text {
        if let d = (card.source?.docId ?? card.docRefs.first).flatMap({ store.data.docs[$0] }) {
            return Text("To do · From a note on \(d.short)")
        }
        return Text("To do · Created by hand")
    }

    /// 概念卡内容「名称：释义」
    static func splitConcept(_ text: String) -> (String, String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = t.range(of: "：") ?? t.range(of: ": ") {
            return (String(t[..<r.lowerBound]), String(t[r.upperBound...]).trimmingCharacters(in: .whitespaces))
        }
        return (t.isEmpty ? String(localized: "(to be filled in)") : t, "")
    }
}

/// 右栏：主题笔记（§4.4、G-14、G-16）
struct NotesColumn: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    let docId: String
    @Binding var topicId: String?
    var justCaptured: String?
    @Environment(\.dynamicTypeSize) private var typeSize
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
                            Text("\(topic?.name ?? String(localized: "Unfiled")) · Topic notes").font(.headline).lineLimit(typeSize.isAccessibilitySize ? nil : 1).multilineTextAlignment(.leading)
                            Image(systemName: "chevron.down").font(.footnote).foregroundStyle(V3.label2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Switch topic notes")
                    .v3Popover(isPresented: $switching) {
                        TopicPickerContent(title: "Switch topic notes", current: topicId, allowNew: false) { topicId = $0 }
                            .environment(store)
                    }
                    Button { adding = true } label: { Image(systemName: "plus").font(.system(size: 15)) }
                        .foregroundStyle(V3.label)
                        .frame(width: 30, height: 30)
                        .background(V3.fill3, in: Circle())
                        .v3TapArea(vertical: 7, horizontal: 7)
                        .buttonStyle(.plain)
                        .accessibilityLabel("New card")
                        .v3Popover(isPresented: $adding) { addMenu }
                }
                .frame(height: typeSize.isAccessibilitySize ? nil : 22)
                Text("Drag a paragraph here to create a card: quote + one-line AI note + source page")
                    .font(.footnote).foregroundStyle(V3.label2).padding(.top, 4).padding(.bottom, 14)
                LazyVStack(spacing: 10) {
                    ForEach(cards) { c in
                        KnowledgeCardView(card: c, isNew: c.id == justCaptured)
                            .onTapGesture { editing = c }
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { editing = c }
                    }
                }
            }
            .padding(.horizontal, 24).padding(.top, 96).padding(.bottom, 40)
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
            addRow("link", "New concept card", .concept)
            addRow("clock", "New question card", .question)
            Text("To create an excerpt card, drag a paragraph from the left.").font(.caption).foregroundStyle(V3.label2)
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
                Image(systemName: icon).font(.v3(18, upTo: .xxLarge)).foregroundStyle(V3.label2).frame(width: 22)
                Text(title).foregroundStyle(V3.label)
                Spacer()
            }
            .font(.v3(15))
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
        VStack(spacing: 0) {
            ZStack {
                Text(isNew ? "New card" : "Edit card").font(.headline).accessibilityAddTraits(.isHeader)
                HStack {
                    headButton("Cancel") { dismiss() }
                    Spacer()
                    headButton("Done", bold: true) {
                        store.knowledge.upsertCard(card)
                        dismiss()
                    }
                }
            }
            .padding(.horizontal, 20).padding(.top, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Picker("Type", selection: $card.kind) {
                        Text("Excerpt").tag(CardKind.excerpt)
                        Text("Concept").tag(CardKind.concept)
                        Text("Question").tag(CardKind.question)
                    }
                    .pickerStyle(.segmented)
                    .padding(.top, 6).padding(.bottom, 14)
                    TextField(placeholder, text: $card.text, axis: .vertical)
                        .font(.v3(15.5)).lineSpacing(5)
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
                        .background(V3.fill3, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    topicGroup
                    docsGroup
                    if card.kind == .excerpt, let src = card.source { sourceGroup(src) }
                    if exists {
                        Button(role: .destructive) { delete() } label: {
                            Text("Delete card").font(.v3(15.5)).foregroundStyle(V3.red)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(V3.cell, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 22)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        .background(V3.grouped.ignoresSafeArea())
        .imageScale(.small)
        .frame(idealWidth: 560, idealHeight: 560)
        .modifier(FittedSheet())
    }

    private var topicGroup: some View {
        let t = store.knowledge.topic(card.topicId)
        return SettingsGroup("Topic") {
            Button { pickingTopic = true } label: {
                HStack(spacing: 10) {
                    TopicDot(color: t?.color ?? V3.label3, size: 8)
                    Text(t?.name ?? String(localized: "Unfiled")).font(.v3(15.5)).foregroundStyle(V3.label)
                    Spacer()
                    Text(verbatim: "›").font(.v3(15)).foregroundStyle(V3.label2)
                }
                .modifier(SettingsRowChrome())
            }
            .v3Popover(isPresented: $pickingTopic) {
                TopicPickerContent(current: card.topicId, allowNew: false) { card.topicId = $0 }.environment(store)
            }
        }
    }

    private var docsGroup: some View {
        SettingsGroup("Linked papers") {
            HStack(alignment: .center, spacing: 10) {
                FlowLayout(spacing: 6) {
                    ForEach(card.docRefs, id: \.self) { id in
                        Text(store.data.docs[id]?.short ?? id)
                            .font(.v3(13, weight: .medium))
                            .padding(.horizontal, 11).padding(.vertical, 3).frame(minHeight: 28)
                            .background(V3.fill3, in: Capsule())
                    }
                }
                Menu {
                    ForEach(store.data.order.filter { !card.docRefs.contains($0) }, id: \.self) { id in
                        Button(store.data.docs[id]?.short ?? id) { card.docRefs.append(id) }
                    }
                } label: { Text("＋ Add").font(.v3(15)).foregroundStyle(V3.tint).fixedSize().v3TapArea(vertical: 12, horizontal: 8) }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(minHeight: 44)
        }
    }

    private func sourceGroup(_ src: CardSource) -> some View {
        SettingsGroup("Source") {
            HStack(spacing: 10) {
                Text("\(store.data.docs[src.docId]?.short ?? src.docId) p. \(src.page ?? 1)").font(.v3(15.5)).foregroundStyle(V3.label)
                Spacer()
                Button {
                    dismiss()
                    router.openPDF(src.docId, page: src.page ?? 1)
                } label: { Text("Back to source ›").font(.v3(15)).foregroundStyle(V3.tint).v3TapArea(vertical: 12, horizontal: 8) }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .frame(minHeight: 44)
        }
    }

    private func headButton(_ title: LocalizedStringKey, bold: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.v3(16, weight: bold ? .semibold : .regular)).foregroundStyle(V3.tint)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var placeholder: LocalizedStringKey {
        switch card.kind {
        case .concept: return "Concept name and meaning"
        case .question: return "A question you want to answer"
        case .excerpt: return "Quoted text"
        }
    }

    private func delete() {
        let snapshot = card
        store.knowledge.deleteCard(card.id)
        dismiss()
        store.toast(String(localized: "Card deleted"), kind: .danger, undo: { [store] in
            store.knowledge.upsertCard(snapshot)
        })
    }
}
