import SwiftUI

/// G-07 搜索结果：文献 / 知识卡 / 原文段落三组，命中词黄色高亮。iPad 侧栏搜索与 iPhone 书库搜索共用。
struct V3SearchResults: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    @State private var results = SearchIndex.Results()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let docs = results.docs.compactMap { store.data.docs[$0] }
            if !docs.isEmpty {
                header(String(localized: "Papers · \(docs.count)"))
                ForEach(docs) { doc in
                    row(action: { router.read(doc.id) }) {
                        DocThumb(doc: doc, width: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(highlighted(doc.title)).font(.v3(15, weight: .semibold, design: .serif))
                            Text("\(doc.short) · \(doc.venue)").font(.caption).foregroundStyle(V3.label2).lineLimit(1)
                        }
                    }
                }
            }
            if !results.cards.isEmpty {
                header(String(localized: "Cards · \(results.cards.count)"))
                ForEach(results.cards) { hit in
                    let card = store.knowledge.cards.first { $0.id == hit.ref }
                    row(action: { if let d = card?.source?.docId, store.data.docs[d] != nil { router.read(d, page: card?.source?.page) } }) {
                        Image(systemName: "note.text").font(.v3(20)).foregroundStyle(V3.tint).frame(width: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(highlighted(card?.text ?? hit.text)).font(.subheadline)
                            if let card { Text(cardCaption(card)).font(.caption).foregroundStyle(V3.label2) }
                        }
                    }
                }
            }
            if !results.passages.isEmpty {
                header(String(localized: "Passages · \(results.passages.count)"))
                ForEach(results.passages) { hit in
                    row(action: { router.read(hit.docId, page: hit.page) }) {
                        Image(systemName: "quote.opening").font(.v3(20)).foregroundStyle(V3.tint).frame(width: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(highlighted(hit.text)).font(.system(.subheadline, design: .serif)).lineLimit(3)
                            Text(passageCaption(hit)).font(.caption).foregroundStyle(V3.label2)
                        }
                    }
                }
            }
            if results.isEmpty && !results.query.isEmpty {
                Text("Nothing found for “\(results.query)”").font(.subheadline).foregroundStyle(V3.label2).padding(.top, 14)
            }
        }
        .task(id: router.searchText) {
            // 输入防抖
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard !Task.isCancelled else { return }
            results = await store.index.search(router.searchText)
        }
    }

    private func header(_ text: String) -> some View {
        Text(text).font(.footnote.weight(.semibold)).foregroundStyle(V3.label2).padding(.top, 14).padding(.bottom, 4)
    }

    private func row<C: View>(action: @escaping () -> Void, @ViewBuilder content: () -> C) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) { content() }
                .padding(.horizontal, 6).padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private func cardCaption(_ card: KnowledgeCard) -> String {
        let kind: String
        switch card.kind {
        case .excerpt: kind = String(localized: "Excerpt")
        case .concept: kind = String(localized: "Concept")
        case .question: kind = String(localized: "Question")
        }
        var parts = [kind]
        if let src = card.source, let d = store.data.docs[src.docId] {
            parts.append(src.page.map { String(localized: "\(d.short) p. \($0)") } ?? d.short)
        }
        if let t = store.knowledge.topic(card.topicId) { parts.append(t.name) }
        return parts.joined(separator: " · ")
    }

    private func passageCaption(_ hit: SearchIndex.Hit) -> String {
        let short = store.data.docs[hit.docId]?.short ?? hit.docId
        return hit.page.map { String(localized: "\(short) p. \($0)") } ?? short
    }

    private func highlighted(_ text: String) -> AttributedString {
        var out = AttributedString(text)
        let q = results.query
        guard !q.isEmpty else { return out }
        var searchStart = out.startIndex
        while searchStart < out.endIndex,
              let r = out[searchStart...].range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) {
            out[r].backgroundColor = V3.highlight
            searchStart = r.upperBound
        }
        return out
    }
}

/// iPad 搜索结果面板（G-07）：左缘 308、圆角 26
struct PadSearchPane: View {
    @Environment(ShellRouter.self) private var router
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Results for “\(router.searchText)”").font(.title3.weight(.semibold))
                    Spacer()
                    Button { router.searchActive = false; router.searchText = "" } label: { Image(systemName: "xmark") }
                        .buttonStyle(V3IconButtonStyle(size: 36, background: V3.fill3))
                        .accessibilityLabel("Close search")
                }
                V3SearchResults()
            }
            .padding(.horizontal, 24).padding(.vertical, 20)
        }
        .scrollIndicators(.hidden)
        .background(V3.cell, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .black.opacity(0.16), radius: 30, y: 20)
    }
}
