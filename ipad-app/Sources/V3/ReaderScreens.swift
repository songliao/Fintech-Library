import SwiftUI
#if canImport(Translation)
import Translation
#endif

/// 收集与菜单的共用动作
@MainActor
struct ReaderActions {
    let store: LibraryStore
    let state: ReaderDocState
    let topicId: String?
    /// iPhone 轻点容易误触，提示条带「撤销」（G-13）；iPad 用拖放，与原型一致不带
    var undoable = false

    /// 收进知识卡：Toast「已生成知识卡（原句 + AI 解读 + 页码）」+ 撤销
    @discardableResult
    func capture(seg: Int?, text: String, page: Int? = nil) -> KnowledgeCard? {
        if let seg, store.capturedSegments(docId: state.docId).contains(seg) { return nil }
        let p = page ?? seg.flatMap { state.page(ofSegment: $0) } ?? state.page
        let card = store.captureExcerpt(docId: state.docId, segment: seg, text: text, page: p, topicId: topicId,
                                        section: seg.flatMap { state.section(before: $0) })
        store.toast(String(localized: "Card created (quote + AI note + page)"), kind: .success, icon: "note.text", undo: undoable ? { [store] in
            store.knowledge.deleteCard(card.id)
        } : nil)
        return card
    }
}

/// 读写页显示的文献：指定的，否则最近打开的，否则书库第一篇
@MainActor
func defaultReaderDoc(_ store: LibraryStore, preferred: String?) -> String? {
    if let preferred, store.data.docs[preferred] != nil { return preferred }
    let docs = store.data.order.compactMap { store.data.docs[$0] }
    return docs.filter { $0.lastOpenedAt != nil }.max { ($0.lastOpenedAt ?? 0) < ($1.lastOpenedAt ?? 0) }?.id ?? docs.first?.id
}

// MARK: - T-U6 iPad 读写分屏

struct SplitReaderView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    let docId: String
    @State private var state: ReaderDocState
    @State private var bridge = ReaderCaptureBridge(mode: .pad)
    @State private var noteTopic: String?
    @State private var justCaptured: String?
    @State private var menu: (seg: Int, text: String, rect: CGRect)?
    @State private var showSettings = false
    @State private var translateText: String?

    init(docId: String) {
        self.docId = docId
        _state = State(initialValue: ReaderDocState(docId: docId))
    }

    var body: some View {
        GeometryReader { geo in
            let portrait = geo.size.height > geo.size.width
            let notesWidth: CGFloat = portrait ? 400 : 470
            HStack(spacing: 0) {
                left(portrait: portrait)
                    .frame(width: geo.size.width - notesWidth - 0.5)
                Rectangle().fill(V3.separator).frame(width: 0.5)
                NotesColumn(docId: docId, topicId: $noteTopic, justCaptured: justCaptured) { dropped in
                    // 长按不动也会让 WebKit 起拖动，所以菜单在真正放下时才收起
                    menu = nil
                    let parsed = ReaderCaptureBridge.parseDrag(dropped)
                    // 其他 App 拖进来的文字没有原文页码，不能当摘录
                    guard parsed.seg != nil || state.mode == .orig else { return }
                    capture(seg: parsed.seg, text: parsed.text)
                }
                .frame(width: notesWidth)
            }
        }
        .ignoresSafeArea()
        .onAppear(perform: open)
        .onChange(of: store.knowledge.cards) { _, _ in syncMarks() }
        .onChange(of: state.mode) { _, m in
            menu = nil
            if m == .dual { state.ensureTranslation(store: store) }
        }
        .sheet(isPresented: $showSettings) { settingsSheet }
        .modifier(SelectionTranslation(text: $translateText))
    }

    private var actions: ReaderActions { ReaderActions(store: store, state: state, topicId: noteTopic) }

    private func left(portrait: Bool) -> some View {
        let doc = store.data.docs[docId]
        return ZStack(alignment: .topLeading) {
            V3.bg
            VStack(alignment: .leading, spacing: 0) {
                Label {
                    Text("\(doc?.short ?? "") · \(modeName) · Page \(state.page)")
                } icon: { Image(systemName: "book") }
                    .font(.caption).tracking(0.6).foregroundStyle(V3.label2)
                    .padding(.leading, portrait ? 44 : 60).padding(.trailing, portrait ? 36 : 60)
                    .padding(.top, 102).padding(.bottom, 7)
                ReaderLeftContent(state: state, bridge: bridge) { action, text, page in
                    pdfAction(action, text: text, page: page)
                }
            }
            if let m = menu { paragraphMenu(m) }
        }
        .overlay(alignment: .bottom) { dock.padding(.bottom, V3.Pad.dockBottom) }
    }

    private var modeName: String {
        switch state.mode {
        case .orig: return String(localized: "Original")
        case .reflow: return String(localized: "AI Reflow")
        case .dual: return String(localized: "Side by side")
        }
    }

    private var dock: some View {
        HStack(spacing: 6) {
            Button { router.go(.atlas) } label: { Image(systemName: "chevron.backward") }
                .buttonStyle(V3IconButtonStyle(size: 36))
                .accessibilityLabel("Back")
            HStack(spacing: 0) {
                ForEach(ReadMode.allCases) { m in
                    let on = state.mode == m
                    Button { state.mode = m } label: {
                        Text(m.title).font(.system(size: 14, weight: on ? .semibold : .medium)).foregroundStyle(V3.label)
                            .padding(.horizontal, 16).frame(maxHeight: .infinity)
                            .background {
                                if on {
                                    RoundedRectangle(cornerRadius: 18, style: .continuous).fill(V3.segmentOn)
                                        .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .v3LargeContent(m.title, icon: "doc.text")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(2).frame(height: 40)
            .background(Color(red: 120 / 255, green: 120 / 255, blue: 128 / 255).opacity(0.14),
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            Button { showSettings = true } label: { Image(systemName: "textformat.size").environment(\.locale, Locale(identifier: "en")) }
                .buttonStyle(V3IconButtonStyle(size: 36))
                .accessibilityLabel("Reading settings")
            Button { router.ask(about: docId) } label: { Image(systemName: "sparkles").foregroundStyle(V3.tint) }
                .buttonStyle(V3IconButtonStyle(size: 36))
                .accessibilityLabel("Ask library")
        }
        .padding(.horizontal, 8)
        .frame(height: V3.Pad.dockHeight)
        .v3Glass(in: Capsule())
    }

    /// G-13 长按段落菜单：收进知识卡 / 高亮 / 拷贝
    private func paragraphMenu(_ m: (seg: Int, text: String, rect: CGRect)) -> some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.001).onTapGesture { menu = nil }
            VStack(alignment: .leading, spacing: 0) {
                menuRow("note.text", "Save to cards") { capture(seg: m.seg, text: m.text) }
                menuRow("highlighter", "Highlight") {
                    state.toggleHighlight(m.seg)
                    syncMarks()
                    store.toast(String(localized: "Highlighted"))
                }
                menuRow("doc.on.doc", "Copy") {
                    UIPasteboard.general.string = m.text
                    store.toast(String(localized: "Copied"))
                }
            }
            .padding(.vertical, 6)
            .frame(width: 240)
            .v3Glass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .offset(x: max(16, m.rect.minX + 40), y: max(120, m.rect.minY + 118 + 8 + min(m.rect.height, 60)))
        }
    }

    private func menuRow(_ icon: String, _ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button {
            menu = nil
            action()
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

    private var settingsSheet: some View {
        ReaderSettingsSheet(
            prefs: $state.prefs,
            translationEnabled: Binding(get: { state.mode == .dual }, set: { state.mode = $0 ? .dual : .reflow }),
            translationBusy: state.translating,
            translationError: state.translationError?.localizedDescription,
            onTranslationRetry: { state.ensureTranslation(store: store, force: true) },
            onReadPDF: { showSettings = false; state.mode = .orig }
        )
        .onDisappear { state.prefs.save() }
    }

    // MARK: 动作

    private func open() {
        state.load(store: store)
        store.markOpened(docId)
        noteTopic = store.data.docs[docId]?.topicIds?.first ?? store.knowledge.topics.first?.id
        if let p = router.readerPage {
            state.pdfNav = PDFNavRequest(page: p, token: 1)
            state.page = p
            state.mode = .orig
            router.readerPage = nil
        }
        bridge.onEvent = { e in
            switch e {
            case .ready: syncMarks()
            case .menu(let seg, let text, let rect): menu = (seg, text, rect)
            case .visible(let seg): if let p = state.page(ofSegment: seg) { state.page = p }
            case .tap, .dragStarted: break
            }
        }
    }

    private func syncMarks() {
        bridge.setMarks(captured: store.capturedSegments(docId: docId), highlighted: state.highlights)
    }

    private func capture(seg: Int?, text: String, page: Int? = nil) {
        guard let card = actions.capture(seg: seg, text: text, page: page) else { return }
        justCaptured = card.id
        syncMarks()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if justCaptured == card.id { justCaptured = nil }
        }
    }

    private func pdfAction(_ a: CapturePDFView.Action, text: String, page: Int) {
        switch a {
        case .capture: capture(seg: nil, text: text, page: page)
        case .highlight: store.toast(String(localized: "Highlighted"))
        case .translate: translateText = text
        case .ask: router.ask(about: docId)
        }
    }
}

/// 原文选区「翻译」：系统翻译面板（iOS 17.4+）
struct SelectionTranslation: ViewModifier {
    @Binding var text: String?
    @Environment(LibraryStore.self) private var store

    func body(content: Content) -> some View {
        if #available(iOS 17.4, *) {
            content.translationPresentation(isPresented: Binding(get: { text != nil }, set: { if !$0 { text = nil } }),
                                            text: text ?? "")
        } else {
            content.onChange(of: text) { _, t in
                guard t != nil else { return }
                text = nil
                store.toast(String(localized: "Translating selected text requires iOS 17.4 or later"))
            }
        }
    }
}

// MARK: - T-U7 iPhone 读写页

struct PhoneReaderView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    let docId: String
    @State private var state: ReaderDocState
    @State private var bridge = ReaderCaptureBridge(mode: .phone)
    @State private var highlightMode = false
    @State private var showSettings = false

    init(docId: String) {
        self.docId = docId
        _state = State(initialValue: ReaderDocState(docId: docId))
    }

    var body: some View {
        let doc = store.data.docs[docId]
        let count = store.knowledge.cards(forDoc: docId).filter { $0.kind == .excerpt }.count
        GeometryReader { geo in
            ZStack(alignment: .top) {
                V3.bg.ignoresSafeArea()
                ReaderLeftContent(state: state, bridge: bridge) { _, _, _ in }
                    // 重排 / 对照：正文从玻璃按钮下方滚过（网页自带 110 顶边距）；PDF 原文让出顶栏
                    .padding(.top, state.mode == .orig || state.bodyHTML == nil ? geo.safeAreaInsets.top + 60 : 0)
                    .ignoresSafeArea()
                HStack {
                    Button { router.phoneReader = false } label: { Image(systemName: "chevron.backward") }
                        .buttonStyle(V3IconButtonStyle(glass: true))
                        .accessibilityLabel("Back")
                    Spacer()
                    Text("\(doc?.short ?? "") · p.\(state.page)")
                        .font(.v3(14, weight: .semibold, upTo: .xxxLarge)).lineLimit(1)
                        .padding(.horizontal, 14).frame(height: 44)
                        .v3Glass(in: Capsule())
                    Spacer()
                    Button { showSettings = true } label: { Image(systemName: "textformat.size").environment(\.locale, Locale(identifier: "en")) }
                        .buttonStyle(V3IconButtonStyle(glass: true))
                        .accessibilityLabel("Reading settings")
                }
                .padding(.horizontal, 12).padding(.top, PhoneChrome.top(safe: geo.safeAreaInsets.top))
            }
            .overlay(alignment: .bottom) {
                VStack(spacing: 12) {
                    ToastStack(toasts: store.toasts).padding(.bottom, -12)
                    OfflineBanner(phone: true).padding(.horizontal, -12)
                    if highlightMode {
                        Label("Highlight mode: tap a paragraph to highlight it without creating a card", systemImage: "highlighter")
                            .font(.v3(12.5, weight: .medium))
                            .padding(.horizontal, 12).padding(.vertical, 6).frame(minHeight: 40)
                            .v3Glass(in: Capsule())
                    }
                    bottomBar(count: count)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, PhoneChrome.bottom(safe: geo.safeAreaInsets.bottom))
            }
        }
        .onAppear(perform: open)
        .onChange(of: store.knowledge.cards) { _, _ in syncMarks() }
        .onChange(of: state.mode) { _, m in if m == .dual { state.ensureTranslation(store: store) } }
        .sheet(isPresented: $showSettings) {
            ReaderSettingsSheet(
                prefs: $state.prefs,
                translationEnabled: Binding(get: { state.mode == .dual }, set: { state.mode = $0 ? .dual : .reflow }),
                translationBusy: state.translating,
                translationError: state.translationError?.localizedDescription,
                onTranslationRetry: { state.ensureTranslation(store: store, force: true) }
            )
            .onDisappear { state.prefs.save() }
        }
    }

    private func bottomBar(count: Int) -> some View {
        HStack {
            Button { state.mode = state.mode == .dual ? .reflow : .dual } label: {
                Image(systemName: "character.book.closed").foregroundStyle(state.mode == .dual ? V3.tint : V3.label)
            }
            .buttonStyle(V3IconButtonStyle())
            .accessibilityLabel("Translation")
            Button { highlightMode.toggle() } label: {
                Image(systemName: "highlighter").foregroundStyle(highlightMode ? V3.tint : V3.label)
            }
            .buttonStyle(V3IconButtonStyle())
            .accessibilityLabel("Highlight")
            Spacer(minLength: 4)
            Button { store.toast(String(localized: "Tap a paragraph to save it as a card")) } label: {
                Label("Save to cards · \(count)", systemImage: "note.text")
                    .font(.v3(15, weight: .semibold, upTo: .xxxLarge)).lineLimit(1).foregroundStyle(.white)
                    .padding(.horizontal, 16).frame(height: 40)
                    .background(V3.tint, in: Capsule())
                    .v3TapArea(vertical: 2)
            }
            .buttonStyle(.plain)
            Spacer(minLength: 4)
            Button {
                router.phoneReader = false
                router.askDoc = docId
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 420_000_000)
                    router.phoneAsk = true
                }
            } label: { Image(systemName: "sparkles").foregroundStyle(V3.tint) }
                .buttonStyle(V3IconButtonStyle())
                .accessibilityLabel("Ask library")
        }
        .padding(.horizontal, 8)
        .frame(height: 54)
        .v3Glass(in: Capsule())
    }

    private func open() {
        state.load(store: store)
        if state.bodyHTML != nil { state.mode = .reflow }
        store.markOpened(docId)
        bridge.onEvent = { e in
            switch e {
            case .ready: syncMarks()
            case .tap(let seg, let text):
                if highlightMode {
                    state.toggleHighlight(seg)
                    syncMarks()
                } else {
                    let topic = store.data.docs[docId]?.topicIds?.first
                    ReaderActions(store: store, state: state, topicId: topic, undoable: true).capture(seg: seg, text: text)
                    syncMarks()
                }
            case .visible(let seg): if let p = state.page(ofSegment: seg) { state.page = p }
            case .menu, .dragStarted: break
            }
        }
    }

    private func syncMarks() {
        bridge.setMarks(captured: store.capturedSegments(docId: docId), highlighted: state.highlights)
    }
}
