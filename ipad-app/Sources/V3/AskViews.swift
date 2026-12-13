import SwiftUI
import UIKit

// MARK: - 共用：范围、会话、动作

@MainActor
enum AskSupport {
    static func scopeDocs(_ store: LibraryStore, _ scope: AskScope) -> [String] { store.scopeDocIds(scope) }

    /// 「范围：{描述} · n 篇 · 只依据书库原文作答」（G-10）
    static func scopeLine(_ store: LibraryStore, _ scope: AskScope) -> String {
        let n = scopeDocs(store, scope).count
        let desc: String
        switch scope.type {
        case .all: desc = String(localized: "Entire library")
        case .doc: desc = scope.ids.first.flatMap { store.data.docs[$0]?.short } ?? ""
        case .topics: desc = scope.ids.compactMap { store.knowledge.topic($0)?.name }.joined(separator: " + ")
        }
        return String(localized: "Scope: \(desc) · \(n) papers · Answers use only your library")
    }

    static func scopeChip(_ scope: AskScope) -> String {
        switch scope.type {
        case .all: return String(localized: "Entire library")
        case .doc: return String(localized: "1 paper")
        case .topics: return String(localized: "\(scope.ids.count) topics")
        }
    }

    static func session(_ router: ShellRouter) -> AskSession {
        router.askSession ?? AskSession(id: UUID().uuidString, title: "", scope: router.askScope, messages: [],
                                        createdAt: nowStamp(), updatedAt: nowStamp())
    }

    static func send(_ text: String, store: LibraryStore, router: ShellRouter) {
        var s = session(router)
        // 对话中途调整过「提问范围」：从这一问开始按新范围检索
        s.scope = router.askScope
        store.ask(text, session: s, run: router.askRun, current: { router.askSession }) { router.askSession = $0 }
    }

    static func newChat(_ router: ShellRouter, store: LibraryStore) {
        router.askRun.task?.cancel()
        router.askRun.phase = .idle
        router.askRun.streaming = ""
        router.askSession = nil
        store.toast(String(localized: "New chat started"))
    }

    /// 回答纯文本 + 文末引用（「复制（含引用）」）
    static func copyText(_ m: AskMessage, store: LibraryStore) -> String {
        let (parts, order) = AnswerParser.parse(m.text)
        var body = ""
        for p in parts {
            body += p.text
            if let n = p.cite, let i = order.firstIndex(of: n) { body += "[\(i + 1)]" }
        }
        let refs = order.enumerated().compactMap { i, n -> String? in
            guard m.citations.indices.contains(n - 1) else { return nil }
            let c = m.citations[n - 1]
            return "[\(i + 1)] \(store.data.docs[c.docId]?.short ?? c.docId)\(c.page.map { String(localized: " p. \($0)") } ?? "")"
        }
        return body + "\n\n" + refs.joined(separator: "\n")
    }

    /// 第 n 段来源的「{简称} 第 {p} 页」，供 VoiceOver 朗读
    static func sourceName(_ n: Int, in m: AskMessage, store: LibraryStore) -> String? {
        guard m.citations.indices.contains(n - 1) else { return nil }
        let c = m.citations[n - 1]
        let short = store.data.docs[c.docId]?.short ?? c.docId
        return c.page.map { String(localized: "\(short) p. \($0)") } ?? short
    }

    static func plain(_ m: AskMessage) -> String {
        AnswerParser.parse(m.text).parts.map(\.text).joined()
    }

    static func citedDocs(_ m: AskMessage) -> [String] {
        let order = AnswerParser.parse(m.text).order
        var out: [String] = []
        for n in order where m.citations.indices.contains(n - 1) {
            let d = m.citations[n - 1].docId
            if !out.contains(d) { out.append(d) }
        }
        return out
    }

    /// 「存为知识卡」：概念卡，内容 = 问题：回答；关联被引用的文献
    static func saveCard(question: String, answer: AskMessage, store: LibraryStore, router: ShellRouter) {
        let docs = citedDocs(answer)
        let topic = (router.askScope.type == .topics ? router.askScope.ids.first : nil)
            ?? docs.compactMap { store.data.docs[$0]?.topicIds?.first }.first
        let card = KnowledgeCard(kind: .concept, topicId: topic, text: "\(question)：\(plain(answer))", docRefs: docs)
        store.knowledge.upsertCard(card)
        let name = store.knowledge.topic(topic)?.name ?? String(localized: "Unfiled")
        store.toast(String(localized: "Saved as card → \(name)"), kind: .success, icon: "note.text")
    }

    /// G-25「生成对比矩阵」：由回答涉及的维度生成新列，跳到文献矩阵
    static func generateMatrix(question: String, answer: AskMessage, store: LibraryStore, router: ShellRouter, phone: Bool) {
        let docs = citedDocs(answer)
        guard let topicId = (router.askScope.type == .topics ? router.askScope.ids.first : nil)
                ?? docs.compactMap({ store.data.docs[$0]?.topicIds?.first }).first else {
            store.toast(String(localized: "The cited papers haven't been filed into a topic yet"))
            return
        }
        Task { @MainActor in
            let system = "Name ONE comparison dimension (\(AIService.outputLanguage), at most \(AIService.limit(6)) characters) that this Q&A is about, suitable as a column of a literature matrix. Return strict JSON: {\"dimension\":\"...\"}"
            guard let obj = try? await AIService.jsonObject(system: system, user: "Q: \(question)\nA: \(plain(answer))", maxTokens: 80, usage: .ask),
                  let dim = (obj["dimension"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !dim.isEmpty else {
                store.toast(String(localized: "Couldn't create the matrix. Please try again."), kind: .danger)
                return
            }
            store.addDimension(dim, topicId: topicId)
            router.focusTopic = topicId
            if phone {
                router.phoneAsk = false
                router.tab = .compare
            } else {
                router.go(.matrix)
            }
            store.toast(String(localized: "Added dimension “\(dim)” from the answer"), kind: .success, icon: "tablecells")
        }
    }

    /// 来源段落里与回答最相关的一句（黄色高亮）
    static func highlighted(_ passage: String, near claim: String) -> AttributedString {
        let seps = CharacterSet(charactersIn: ".。;；!?！？")
        var sentences: [Range<String.Index>] = []
        var start = passage.startIndex
        for i in passage.indices where passage[i].unicodeScalars.allSatisfy({ seps.contains($0) }) {
            let end = passage.index(after: i)
            sentences.append(start..<end)
            start = end
        }
        if start < passage.endIndex { sentences.append(start..<passage.endIndex) }
        let words = Set(claim.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 })
        let cjk = Set(claim.filter { $0.unicodeScalars.first?.properties.isIdeographic ?? false })
        func score(_ r: Range<String.Index>) -> Int {
            let s = passage[r].lowercased()
            return words.filter { s.contains($0) }.count * 3 + cjk.filter { s.contains($0) }.count
        }
        var out = AttributedString(passage)
        guard let best = sentences.max(by: { score($0) < score($1) }), score(best) > 0,
              let lo = AttributedString.Index(best.lowerBound, within: out),
              let hi = AttributedString.Index(best.upperBound, within: out) else { return out }
        out[lo..<hi].backgroundColor = V3.highlight
        return out
    }

    /// 命中句：优先用模型逐字摘出的依据（已校验在原文里），否则退回词面重合最多的一句
    static func evidence(_ c: Citation, near claim: String) -> AttributedString {
        let passage = c.quote ?? ""
        guard let hit = c.hit, !hit.isEmpty else { return highlighted(passage, near: claim) }
        var out = AttributedString(passage)
        guard let r = out.range(of: hit) else { return highlighted(passage, near: claim) }
        out[r].backgroundColor = V3.highlight
        return out
    }
}

/// 回答正文：文字 + 内嵌编号引用 chip（tint-soft 底；选中为 tint 实底白字）；流式时末尾有光标。
/// chip 是文本里的链接（flcite://n），点击切换来源；VoiceOver 朗读为链接。
struct AnswerText: View {
    let raw: String
    var selected: Int?
    var streaming = false
    /// 来源编号 → 朗读用的「简称 第 p 页」（T-X4）
    var sourceName: (Int) -> String? = { _ in nil }
    var onCite: (Int) -> Void
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        if voiceOver && !streaming {
            let order = AnswerParser.parse(raw).order
            content.accessibilityRepresentation {
                VStack {
                    Text(Self.spoken(raw, sourceName: sourceName))
                    ForEach(Array(order.enumerated()), id: \.offset) { i, n in
                        Button(Self.citeLabel(i + 1, sourceName(n))) { onCite(n) }
                    }
                }
            }
        } else {
            content
        }
    }

    /// 「引用 {i}，{简称} 第 {p} 页」
    static func citeLabel(_ index: Int, _ source: String?) -> String {
        guard let source else { return String(localized: "Citation \(index)") }
        return String(localized: "Citation \(index), \(source)")
    }

    static func spoken(_ raw: String, sourceName: (Int) -> String?) -> String {
        let (parts, order) = AnswerParser.parse(raw)
        return parts.map { p in
            guard let n = p.cite, let i = order.firstIndex(of: n) else { return p.text }
            return p.text + " (" + citeLabel(i + 1, sourceName(n)) + ")"
        }.joined()
    }

    private var content: some View {
        Self.text(raw, selected: selected, streaming: streaming)
            .font(.v3(16)).lineSpacing(8)
            .tint(V3.tint)
            .v3CiteChips()
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == "flcite", let n = Int(url.host ?? "") else { return .systemAction }
                onCite(n)
                return .handled
            })
    }

    @MainActor
    static func text(_ raw: String, selected: Int?, streaming: Bool) -> Text {
        let (parts, order) = AnswerParser.parse(raw)
        var out = Text(verbatim: "")
        for p in parts {
            out = out + Text(verbatim: p.text)
            guard let n = p.cite, let i = order.firstIndex(of: n) else { continue }
            out = out + CiteText.chip("\(i + 1)", on: selected == n, link: URL(string: "flcite://\(n)"))
        }
        if streaming { out = out + Text(verbatim: " ▍").foregroundColor(V3.tint) }
        return out
    }
}

struct AskProgressView: View {
    let run: AskRun
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                Text("Searching passages in \(run.scopeCount) papers…")
                if run.phase == .generating { Text("✓ Found \(run.found) passages").foregroundStyle(V3.tint) }
            }
            if run.phase == .generating {
                Label("Writing the answer…", systemImage: "sparkles")
            }
        }
        .font(.subheadline).foregroundStyle(V3.label2)
    }
}

/// G-24 提问范围
struct ScopePickerContent: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    @State private var tab: AskScopeType = .all
    @State private var picks: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Question scope").font(.caption.weight(.semibold)).foregroundStyle(V3.label2).padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 4)
            Picker("Question scope", selection: $tab) {
                Text("Entire library").tag(AskScopeType.all)
                Text("Choose a topic").tag(AskScopeType.topics)
                Text("Single paper").tag(AskScopeType.doc)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 14).padding(.top, 4).padding(.bottom, 8)
            switch tab {
            case .all:
                footer("Searches all \(store.data.order.count) papers")
            case .topics:
                ForEach(store.knowledge.topics) { t in
                    Button {
                        if picks.contains(t.id) { picks.remove(t.id) } else { picks.insert(t.id) }
                        apply()
                    } label: {
                        HStack(spacing: 12) {
                            TopicDot(color: t.color)
                            Text(t.name).foregroundStyle(V3.label)
                            Spacer()
                            Image(systemName: picks.contains(t.id) ? "checkmark.circle.fill" : "checkmark.circle")
                                .foregroundStyle(picks.contains(t.id) ? V3.tint : V3.label3)
                        }
                        .font(.v3(15)).padding(.horizontal, 16).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                footer("\(picks.count) topics selected · \(store.scopeDocIds(AskScope(type: .topics, ids: Array(picks))).count) papers")
            case .doc:
                let id = router.askScope.type == .doc ? router.askScope.ids.first : nil
                Menu {
                    ForEach(store.data.order, id: \.self) { d in
                        Button(store.data.docs[d]?.short ?? d) { router.askScope = AskScope(type: .doc, ids: [d]) }
                    }
                } label: {
                    HStack(spacing: 12) {
                        if let id, let doc = store.data.docs[id] {
                            DocThumb(doc: doc, width: 24)
                            Text(doc.short).foregroundStyle(V3.label).lineLimit(1)
                        } else {
                            Text("Choose a paper").foregroundStyle(V3.label2)
                        }
                        Spacer()
                        Text("Change ›").foregroundStyle(V3.tint)
                    }
                    .font(.v3(15)).padding(.horizontal, 16).frame(minHeight: 44)
                }
                footer("Answers use only this paper")
            }
        }
        .padding(.vertical, 6)
        .frame(width: 330)
        .presentationCompactAdaptation(.popover)
        .onAppear {
            tab = router.askScope.type
            picks = router.askScope.type == .topics ? Set(router.askScope.ids) : []
        }
        .onChange(of: tab) { _, t in
            switch t {
            case .all: router.askScope = AskScope(type: .all, ids: [])
            case .topics: apply()
            case .doc:
                if router.askScope.type != .doc, let first = store.data.order.first {
                    router.askScope = AskScope(type: .doc, ids: [first])
                }
            }
        }
    }

    private func apply() {
        router.askScope = AskScope(type: .topics, ids: store.knowledge.topics.map(\.id).filter { picks.contains($0) })
    }

    private func footer(_ s: LocalizedStringKey) -> some View {
        Text(s).font(.caption).foregroundStyle(V3.label2).padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 6)
    }
}

/// G-28 历史对话
struct HistoryContent: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Past chats").font(.caption.weight(.semibold)).foregroundStyle(V3.label2).padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 4)
            if store.knowledge.sessions.isEmpty {
                Text("No chats yet").font(.subheadline).foregroundStyle(V3.label2).padding(16)
            }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(store.knowledge.sessions) { s in
                        Button {
                            router.askRun.task?.cancel()
                            router.askRun.phase = .done
                            router.askScope = s.scope
                            router.askSession = s
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.title.isEmpty ? String(localized: "New chat") : s.title).lineLimit(1).foregroundStyle(V3.label)
                                    Text(Self.when(s.updatedAt)).font(.caption).foregroundStyle(V3.label2)
                                }
                                Spacer()
                                if router.askSession?.id == s.id { Image(systemName: "checkmark.circle").foregroundStyle(V3.label2) }
                            }
                            .font(.v3(15)).padding(.horizontal, 16).frame(minHeight: 50).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 360)
        }
        .padding(.vertical, 6)
        .frame(width: 320)
        .presentationCompactAdaptation(.popover)
    }

    static func when(_ t: Double) -> String {
        let d = Date(timeIntervalSince1970: t)
        let cal = Calendar.current
        let f = DateFormatter()
        f.locale = Locale.current
        if cal.isDateInToday(d) { f.dateFormat = "HH:mm"; return String(localized: "Today \(f.string(from: d))") }
        if cal.isDateInYesterday(d) { return String(localized: "Yesterday") }
        f.setLocalizedDateFormatFromTemplate("MMMd")
        return f.string(from: d)
    }
}

// MARK: - T-U10 iPad 问书库

struct PadAskView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    @FocusState private var focused: Bool
    @State private var draft = ""
    @State private var selected: (msg: String, cite: Int)?
    @State private var scopeOpen = false
    @State private var historyOpen = false

    var body: some View {
        GeometryReader { geo in
            let portrait = geo.size.height > geo.size.width
            let srcWidth: CGFloat = portrait ? 420 : 520
            let leading: CGFloat = portrait ? V3.Pad.portraitLeading : V3.Pad.contentLeading
            ZStack(alignment: .topLeading) {
                V3.canvas.ignoresSafeArea()
                HStack(spacing: 0) {
                    chat(leading: leading, trailing: portrait ? 28 : 60, chatWidth: geo.size.width - srcWidth - 0.5)
                        .frame(width: geo.size.width - srcWidth - 0.5)
                    Rectangle().fill(V3.separator).frame(width: 0.5)
                    sourcePane.frame(width: srcWidth)
                }
                .frame(width: geo.size.width, height: geo.size.height)
                HStack(spacing: 8) {
                    Button { historyOpen = true } label: {
                        Label("History", systemImage: "clock")
                            .font(.v3(15, weight: .semibold, upTo: .xxxLarge)).foregroundStyle(V3.label)
                            .padding(.horizontal, 16).frame(height: 36)
                            .v3Glass(in: Capsule(), interactive: true)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                        .v3Popover(isPresented: $historyOpen) { HistoryContent() }
                    Button { AskSupport.newChat(router, store: store); selected = nil } label: { Image(systemName: "plus") }
                        .buttonStyle(V3IconButtonStyle(size: 36, glass: true))
                        .accessibilityLabel("New chat")
                }
                .frame(width: geo.size.width - srcWidth - 28, alignment: .trailing)
                .padding(.top, 46)
                composer
                    .padding(.leading, leading)
                    .frame(width: geo.size.width - srcWidth - (portrait ? 28 : 60))
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 30)
            }
        }
        .ignoresSafeArea()
    }

    private var session: AskSession { AskSupport.session(router) }

    private func chat(leading: CGFloat, trailing: CGFloat, chatWidth: CGFloat) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(AskSupport.scopeLine(store, router.askScope)).font(.caption).foregroundStyle(V3.label2)
                        .frame(maxWidth: .infinity).padding(.bottom, 16)
                    AskThread(session: session, phone: false, contentWidth: chatWidth - leading - trailing,
                              selected: selected) { msg, n in selected = (msg, n) }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.top, 96).padding(.bottom, 130).padding(.leading, leading).padding(.trailing, trailing)
            }
            .scrollIndicators(.hidden)
            .onChange(of: router.askRun.streaming) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: session.messages.count) { _, _ in
                withAnimation { proxy.scrollTo("end", anchor: .bottom) }
                selectFirstCite()
            }
        }
    }

    private func selectFirstCite() {
        guard let m = session.messages.last(where: { $0.role == "assistant" }),
              let n = AnswerParser.parse(m.text).order.first else { return }
        selected = (m.id, n)
    }

    @ViewBuilder
    private var sourcePane: some View {
        let msg = selected.flatMap { s in session.messages.first { $0.id == s.msg } }
        ScrollView {
            if let msg, let sel = selected, msg.citations.indices.contains(sel.cite - 1),
               let doc = store.data.docs[msg.citations[sel.cite - 1].docId] {
                let c = msg.citations[sel.cite - 1]
                let order = AnswerParser.parse(msg.text).order
                let claim = AnswerParser.parse(msg.text).parts.first { $0.cite == sel.cite }?.text ?? ""
                VStack(alignment: .leading, spacing: 0) {
                    Text("Source \((order.firstIndex(of: sel.cite) ?? 0) + 1) · Page \(c.page ?? 1)").font(.caption).tracking(0.7).foregroundStyle(V3.label2)
                    HStack(spacing: 12) {
                        DocThumb(doc: doc, width: 44, colorBand: true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(doc.title).font(.v3(17, weight: .semibold, design: .serif)).lineLimit(3)
                            Text([doc.short, doc.venue].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(V3.label2)
                        }
                    }
                    .padding(.top, 10).padding(.bottom, 18)
                    Text(AskSupport.evidence(c, near: claim))
                        .font(.v3(16, design: .serif)).lineSpacing(8)
                    HStack(spacing: 8) {
                        Button { router.read(doc.id, page: c.page) } label: { Label("Open in source", systemImage: "book") }
                            .buttonStyle(V3ButtonStyle(filled: true))
                        Button {
                            store.captureExcerpt(docId: doc.id, segment: nil, text: c.quote ?? "", page: c.page,
                                                 topicId: doc.topicIds?.first, section: nil)
                            store.toast(String(localized: "Added to cards"), kind: .success, icon: "highlighter")
                        } label: { Label("Excerpt", systemImage: "highlighter") }
                            .buttonStyle(V3ButtonStyle())
                    }
                    .padding(.top, 18)
                }
                .padding(.horizontal, 34).padding(.top, 96).padding(.bottom, 40)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .scrollIndicators(.hidden)
        .background(V3.bg)
    }

    private var composer: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles").foregroundStyle(V3.label2)
            if Connectivity.shared.isOffline {
                Text("You can't ask questions while offline. Past chats are still available.").foregroundStyle(V3.label2)
                Spacer(minLength: 0)
            } else if AIService.currentToken == nil {
                Text("Set an API key to ask your library").foregroundStyle(V3.label2)
                Spacer()
                Button("Open Settings") { router.showSettings = true }.buttonStyle(V3ButtonStyle(filled: true))
            } else {
                TextField("Ask your library…", text: $draft)
                    .focused($focused)
                    .submitLabel(.send)
                    .onSubmit(send)
                Button { scopeOpen = true } label: {
                    Label(AskSupport.scopeChip(router.askScope), systemImage: "square.3.layers.3d")
                        .labelStyle(TightLabelStyle(spacing: 5))
                        .font(.v3(13, weight: .medium)).foregroundStyle(V3.label2)
                        .padding(.horizontal, 11).padding(.vertical, 3).frame(minHeight: 28)
                        .background(V3.fill3, in: Capsule())
                        .v3TapArea(vertical: 8)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Question scope")
                .v3Popover(isPresented: $scopeOpen, edge: .bottom) { ScopePickerContent() }
                // 麦克风：聚焦输入框，用键盘自带的听写输入
                Button { focused = true } label: { Image(systemName: "mic").foregroundStyle(V3.tint) }
                    .buttonStyle(V3IconButtonStyle(size: 36))
                    .accessibilityLabel("Voice input")
                Button(action: send) {
                    Image(systemName: "arrow.up").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 36, height: 36).background(V3.tint, in: Circle())
                        .v3TapArea(vertical: 4, horizontal: 4)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Send")
            }
        }
        .font(.v3(16))
        .padding(.leading, 18).padding(.trailing, 8)
        .frame(minHeight: 56)
        .v3Glass(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private func send() {
        let t = draft
        draft = ""
        // iPad：发送后收起键盘，回答区保持完整高度
        focused = false
        AskSupport.send(t, store: store, router: router)
    }
}

/// 对话串（iPad 与 iPhone 共用）
struct AskThread: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    let session: AskSession
    let phone: Bool
    /// 对话内容区宽度：用户气泡最大宽 = iPad 72% / iPhone 86%
    var contentWidth: CGFloat
    var selected: (msg: String, cite: Int)?
    var onCite: (String, Int) -> Void
    @State private var importOpen = false
    @State private var scopeOpen = false

    var body: some View {
        let run = router.askRun
        let pairs = Self.pairs(session.messages)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(pairs.enumerated()), id: \.offset) { i, pair in
                let isLast = i == pairs.count - 1
                bubble(pair.q.text)
                answer(question: pair.q.text, message: pair.a, isLast: isLast, run: run)
            }
            if !phone, run.phase == .done, AIService.currentToken != nil, let follows = session.messages.last?.followUps, !follows.isEmpty {
                Text("Keep asking").font(.footnote.weight(.semibold)).foregroundStyle(V3.label2).padding(.top, 6)
                FlowChips(items: follows) { AskSupport.send($0, store: store, router: router) }.padding(.top, 10)
            }
        }
    }

    static func pairs(_ msgs: [AskMessage]) -> [(q: AskMessage, a: AskMessage?)] {
        var out: [(AskMessage, AskMessage?)] = []
        for m in msgs {
            if m.role == "user" { out.append((m, nil)) } else if !out.isEmpty { out[out.count - 1].1 = m }
        }
        return out
    }

    private func bubble(_ text: String) -> some View {
        Text(text)
            .font(.v3(16)).lineSpacing(3).foregroundStyle(.white)
            .padding(.horizontal, 16).padding(.vertical, 13.5)
            .background(V3.tint, in: UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: 20, bottomTrailingRadius: 6, topTrailingRadius: 20, style: .continuous))
            .frame(maxWidth: contentWidth * (phone ? 0.86 : 0.72), alignment: .trailing)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    @ViewBuilder
    private func answer(question: String, message: AskMessage?, isLast: Bool, run: AskRun) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let m = message, m.text == "NO_EVIDENCE" {
                AIBadge(text: "No evidence found")
                Text("Nothing relevant was found in your library. None of the \(store.scopeDocIds(session.scope).count) papers in the current scope has a passage that can be cited.")
                    .font(.v3(16)).lineSpacing(6)
                HStack(spacing: 6) {
                    V3Chip(on: false, action: { scopeOpen = true }) { Text("Widen the scope") }
                        .v3Popover(isPresented: $scopeOpen) { ScopePickerContent() }
                    V3Chip(on: false, action: { importOpen = true }) { Text("Import related papers") }
                        .v3Popover(isPresented: $importOpen) { ImportMenuContent() }
                }
            } else if let m = message {
                let docs = AskSupport.citedDocs(m).count
                AIBadge(text: phone ? "Cites \(docs) papers" : "Answer · Cites \(docs) papers")
                AnswerText(raw: m.text, selected: selected?.msg == m.id ? selected?.cite : nil,
                           sourceName: { AskSupport.sourceName($0, in: m, store: store) }) { onCite(m.id, $0) }
                actions(question: question, message: m)
            } else if isLast {
                switch run.phase {
                case .retrieving:
                    AIBadge(text: "Searching")
                    AskProgressView(run: run)
                    Shimmer(lines: 3)
                case .generating:
                    if run.streaming.isEmpty {
                        AIBadge(text: "Searching")
                        AskProgressView(run: run)
                        Shimmer(lines: 3)
                    } else {
                        AIBadge(text: phone ? "Citations" : "Answer")
                        AnswerText(raw: run.streaming, streaming: true) { _ in }
                    }
                case .failed(let msg):
                    if AIService.currentToken == nil {
                        AIKeyLine(action: String(localized: "Answer"))
                    } else {
                        AIFailLine(action: String(localized: "Answer"), message: msg) { retry(question) }
                    }
                default:
                    EmptyView()
                }
            }
        }
        .padding(.top, 20).padding(.bottom, 26)
    }

    @ViewBuilder
    private func actions(question: String, message m: AskMessage) -> some View {
        if phone {
            let (_, order) = AnswerParser.parse(m.text)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Array(order.enumerated()), id: \.offset) { i, n in
                        if m.citations.indices.contains(n - 1) {
                            let c = m.citations[n - 1]
                            let name = store.data.docs[c.docId].map { Abbrev.surname(of: $0.authors.first ?? $0.short) } ?? ""
                            V3Chip(on: false, action: { onCite(m.id, n) }) {
                                CiteChip(index: i + 1)
                                Text("\(name) p.\(c.page ?? 1)")
                            }
                            .accessibilityLabel(AnswerText.citeLabel(i + 1, AskSupport.sourceName(n, in: m, store: store)))
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .padding(.top, 3)
            HStack(spacing: 8) {
                Button { AskSupport.saveCard(question: question, answer: m, store: store, router: router) } label: { Label("Save as card", systemImage: "note.text") }
                    .buttonStyle(V3ButtonStyle())
                Button { AskSupport.generateMatrix(question: question, answer: m, store: store, router: router, phone: true) } label: { Label("Compare these", systemImage: "tablecells") }
                    .buttonStyle(V3ButtonStyle())
            }
        } else {
            HStack(spacing: 8) {
                Button { AskSupport.saveCard(question: question, answer: m, store: store, router: router) } label: { Label("Save as card", systemImage: "note.text") }
                    .buttonStyle(V3ButtonStyle())
                Button { AskSupport.generateMatrix(question: question, answer: m, store: store, router: router, phone: false) } label: { Label("Create matrix", systemImage: "tablecells") }
                    .buttonStyle(V3ButtonStyle())
                Button {
                    UIPasteboard.general.string = AskSupport.copyText(m, store: store)
                    store.toast(String(localized: "Copied, with citations at the end"))
                } label: { Label("Copy (with citations)", systemImage: "quote.opening") }
                    .buttonStyle(V3ButtonStyle())
            }
            .padding(.top, 6)
        }
    }

    private func retry(_ question: String) {
        var s = session
        if s.messages.last?.role == "user" { s.messages.removeLast() }
        router.askSession = s
        AskSupport.send(question, store: store, router: router)
    }
}

/// 自动换行的 chip 组（追问建议）
struct FlowChips: View {
    let items: [String]
    var onTap: (String) -> Void
    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(items, id: \.self) { s in
                V3Chip(on: false, action: { onTap(s) }) { Text(s) }
            }
        }
    }
}

// MARK: - T-U11 iPhone 问书库

struct PhoneAskShell: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    @FocusState private var focused: Bool
    @State private var draft = ""
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var sheetCite: (msg: String, cite: Int)?
    @State private var moreOpen = false
    @State private var scopeOpen = false
    @State private var historyOpen = false

    var body: some View {
        let session = AskSupport.session(router)
        GeometryReader { geo in
            ZStack(alignment: .top) {
                V3.bg.ignoresSafeArea()
                if store.data.order.isEmpty {
                    AskEmptyCard(width: 340).padding(.horizontal, 31).frame(maxHeight: .infinity)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 0) {
                                AskThread(session: session, phone: true, contentWidth: geo.size.width - 36, selected: sheetCite ?? Self.firstCite(session)) { m, n in
                                    withAnimation(.spring(duration: 0.35)) { sheetCite = (m, n) }
                                }
                                Color.clear.frame(height: 1).id("end")
                            }
                            .padding(.horizontal, 18).padding(.top, 47).padding(.bottom, 120)
                        }
                        .scrollIndicators(.hidden)
                        .scrollDismissesKeyboard(.interactively)
                        .onChange(of: router.askRun.streaming) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
                        .onChange(of: session.messages.count) { _, _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
                    }
                }
                topBar(safeTop: geo.safeAreaInsets.top)
                composer
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.horizontal, 12).padding(.bottom, PhoneChrome.bottom(safe: geo.safeAreaInsets.bottom))
                if let sc = sheetCite, let m = session.messages.first(where: { $0.id == sc.msg }) {
                    citeSheet(m, n: sc.cite, bottomInset: geo.safeAreaInsets.bottom)
                }
            }
            .overlay(alignment: .bottom) {
                VStack(spacing: 8) {
                    ToastStack(toasts: store.toasts).padding(.bottom, -24)
                    if sheetCite == nil { OfflineBanner(phone: true) }
                }
                // 原型：离线提示距屏幕底 98，Toast 距底 104
                .padding(.bottom, 72 + PhoneChrome.bottom(safe: geo.safeAreaInsets.bottom))
            }
        }
    }

    /// 默认选中最后一条回答的第一个引用（原型 cite 初始为第 1 条）
    private static func firstCite(_ session: AskSession) -> (msg: String, cite: Int)? {
        guard let m = session.messages.last(where: { $0.role == "assistant" }),
              let n = AnswerParser.parse(m.text).order.first else { return nil }
        return (m.id, n)
    }

    private func topBar(safeTop: CGFloat) -> some View {
        HStack {
            Button { router.phoneAsk = false } label: { Image(systemName: "chevron.backward") }
                .buttonStyle(V3IconButtonStyle(glass: true))
                .accessibilityLabel("Back")
            Spacer()
            Button { scopeOpen = true } label: {
                Label("Ask library · \(store.scopeDocIds(router.askScope).count) papers", systemImage: "square.3.layers.3d")
                    .font(.v3(14, weight: .semibold, upTo: .xxxLarge)).lineLimit(1).foregroundStyle(V3.label)
                    .padding(.horizontal, 14).frame(height: 40)
                    .v3Glass(in: Capsule(), interactive: true)
                    .v3TapArea(vertical: 2)
            }
            .buttonStyle(.plain)
            .v3Popover(isPresented: $scopeOpen) { ScopePickerContent() }
            Spacer()
            Button { moreOpen = true } label: { Image(systemName: "ellipsis") }
                .buttonStyle(V3IconButtonStyle(glass: true))
                .accessibilityLabel("More")
                .v3Popover(isPresented: $moreOpen) { moreMenu }
                // 同一个视图上挂两个弹出层会互相抢占：历史对话挂在背景的透明视图上
                .background { Color.clear.v3Popover(isPresented: $historyOpen) { HistoryContent() } }
        }
        .padding(.horizontal, 12).padding(.top, PhoneChrome.top(safe: safeTop))
    }

    /// G-26 更多：新对话 / 历史对话 / 调整范围 / 复制全部（含引用）
    private var moreMenu: some View {
        VStack(alignment: .leading, spacing: 0) {
            row("plus", "New chat") { moreOpen = false; AskSupport.newChat(router, store: store) }
            row("clock", "Past chats") { moreOpen = false; delayed { historyOpen = true } }
            row("square.3.layers.3d", "Change scope") { moreOpen = false; delayed { scopeOpen = true } }
            Divider().padding(.vertical, 4)
            row("quote.opening", "Copy all (with citations)") {
                moreOpen = false
                let s = AskSupport.session(router)
                let text = AskThread.pairs(s.messages).map { p in
                    "Q: \(p.q.text)\n" + (p.a.map { AskSupport.copyText($0, store: store) } ?? "")
                }.joined(separator: "\n\n")
                UIPasteboard.general.string = text
                store.toast(String(localized: "Copied, with citations at the end"))
            }
        }
        .padding(.vertical, 6)
        .frame(width: 250)
        .presentationCompactAdaptation(.popover)
    }

    private func delayed(_ f: @escaping () -> Void) {
        Task { @MainActor in try? await Task.sleep(nanoseconds: 550_000_000); f() }
    }

    private func row(_ icon: String, _ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.v3(18, upTo: .xxLarge)).foregroundStyle(V3.label2).frame(width: 22)
                Text(title).foregroundStyle(V3.label)
                Spacer()
            }
            .font(.v3(15)).padding(.horizontal, 16).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var composer: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles").foregroundStyle(V3.label2)
            if Connectivity.shared.isOffline {
                Text("You can't ask questions while offline").font(.v3(14)).foregroundStyle(V3.label2)
                Spacer(minLength: 0)
            } else if AIService.currentToken == nil {
                Text("Set an API key first").font(.v3(14)).foregroundStyle(V3.label2)
                Spacer()
                Button("Open Settings") { router.showSettings = true }.buttonStyle(V3ButtonStyle(filled: true))
            } else {
                TextField("Keep asking…", text: $draft).focused($focused).submitLabel(.send).onSubmit(send)
                Button { focused = true } label: { Image(systemName: "mic").foregroundStyle(V3.tint) }
                    .buttonStyle(V3IconButtonStyle(size: 36))
                    .accessibilityLabel("Voice input")
                Button(action: send) {
                    Image(systemName: "arrow.up").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 36, height: 36).background(V3.tint, in: Circle())
                        .v3TapArea(vertical: 4, horizontal: 4)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Send")
            }
        }
        .font(.v3(16))
        .padding(.leading, 16).padding(.trailing, 6)
        .frame(minHeight: 54)
        .v3Glass(in: RoundedRectangle(cornerRadius: 27, style: .continuous))
    }

    private func send() {
        let t = draft
        draft = ""
        AskSupport.send(t, store: store, router: router)
    }

    /// 引用表单：高 440，上圆角 38、下圆角 50；点遮罩关闭
    private func citeSheet(_ m: AskMessage, n: Int, bottomInset: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.2).ignoresSafeArea()
                .onTapGesture { withAnimation { sheetCite = nil } }
            if m.citations.indices.contains(n - 1), let doc = store.data.docs[m.citations[n - 1].docId] {
                let c = m.citations[n - 1]
                let claim = AnswerParser.parse(m.text).parts.first { $0.cite == n }?.text ?? ""
                VStack(alignment: .leading, spacing: 0) {
                    Capsule().fill(V3.label3).frame(width: 38, height: 5).frame(maxWidth: .infinity).padding(.bottom, 10)
                    HStack(spacing: 12) {
                        DocThumb(doc: doc, width: 40, colorBand: true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(doc.title).font(.v3(16, weight: .semibold, design: .serif)).lineLimit(2)
                            Text("\(doc.short) · Page \(c.page ?? 1)").font(.caption).foregroundStyle(V3.label2)
                        }
                    }
                    let quote = Text(AskSupport.evidence(c, near: claim))
                        .font(.v3(17, design: .serif)).lineSpacing(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    // 原文短时按钮紧跟其后；放不下时原文区域滚动
                    ViewThatFits(in: .vertical) {
                        quote
                        ScrollView { quote }.scrollIndicators(.hidden)
                    }
                    .padding(.top, 16)
                    HStack(spacing: 8) {
                        Button {
                            sheetCite = nil
                            router.phoneAsk = false
                            router.read(doc.id, page: c.page)
                        } label: { Label("Open original page \(c.page ?? 1)", systemImage: "book").frame(maxWidth: .infinity) }
                            .buttonStyle(V3ButtonStyle(filled: true))
                        Button {
                            store.captureExcerpt(docId: doc.id, segment: nil, text: c.quote ?? "", page: c.page,
                                                 topicId: doc.topicIds?.first, section: nil)
                            store.toast(String(localized: "Added to cards"), kind: .success, icon: "highlighter")
                        } label: { Label("Excerpt", systemImage: "highlighter") }
                            .buttonStyle(V3ButtonStyle())
                    }
                    .padding(.top, 18)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 22).padding(.top, 10).padding(.bottom, 24)
                .frame(height: typeSize.isAccessibilitySize ? 620 : 440)
                .v3Glass(in: UnevenRoundedRectangle(topLeadingRadius: 38, bottomLeadingRadius: 50, bottomTrailingRadius: 50, topTrailingRadius: 38, style: .continuous))
                .padding(6)
                .transition(.move(edge: .bottom))
            }
        }
        .ignoresSafeArea(edges: .bottom)
    }
}
