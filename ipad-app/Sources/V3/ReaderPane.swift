import SwiftUI
import PDFKit

/// 读写页左栏的三种模式（§4.4）：原文 = 现有 PDFKit；重排 = 现有 AI 重排；对照 = 现有逐段对照
enum ReadMode: String, CaseIterable, Identifiable {
    case orig, reflow, dual
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .orig: return "Original"
        case .reflow: return "Reflow"
        case .dual: return "Side by side"
        }
    }
}

/// 一篇文献在读写页里的状态：重排正文、翻译、段落 → 页码
@MainActor
@Observable
final class ReaderDocState {
    let docId: String
    var mode: ReadMode = .reflow
    var prefs = ReaderPrefs.load(defaultWide: false)
    private(set) var bodyHTML: String?
    private(set) var meta: AICacheMeta?
    private(set) var blocks: [ReaderContent.TranslationBlock] = []
    private(set) var pageMap: [Int] = []
    var translation: AIService.ReflowTranslation?
    var translating = false
    var translationError: Error?
    var job = AIJob()
    var generating = false
    /// 当前页（原文模式来自 PDFView，重排模式来自最上方可见段落）
    var page = 1
    var pdfNav = PDFNavRequest(page: 1, token: 0)
    var highlights: Set<Int>

    init(docId: String) {
        self.docId = docId
        highlights = Set(UserDefaults.standard.array(forKey: "v3.highlights.\(docId)") as? [Int] ?? [])
        // 用户还没调过阅读设置时，按 §4.4 / §4.5：衬线正文、18pt 档、白纸（systemBackground）
        var p = ReaderPrefs.load(defaultWide: false)
        if UserDefaults.standard.data(forKey: "readerPrefs") == nil {
            p.font = .songti
            p.fs = 2
            p.paper = .white
        }
        prefs = p
    }

    func load(store: LibraryStore) {
        meta = store.aiMeta[docId]
        if let raw = store.cachedHTML(docId) {
            setBody(ReaderContent.prepare(raw, meta: meta, id: docId), store: store)
        } else {
            mode = .orig
        }
    }

    private func setBody(_ body: String, store: LibraryStore) {
        bodyHTML = body
        blocks = ReaderContent.translationBlocks(body)
        let texts = blocks.map(\.text)
        let url = store.pdfURL(docId)
        Task.detached(priority: .utility) {
            let pages = SearchIndex.pageTexts(url)
            let map = ReaderPageMap.build(blocks: texts, pages: pages)
            await MainActor.run { self.pageMap = map }
        }
        if let meta, let cached = AIService.loadReflowTranslation(id: docId, meta: meta, store: store) {
            translation = cached
        }
    }

    func page(ofSegment i: Int) -> Int? {
        pageMap.indices.contains(i) ? pageMap[i] : nil
    }

    /// 段落所在的最近一个节标题（给 AI 解读做上下文）
    func section(before i: Int) -> String? {
        guard blocks.indices.contains(i) else { return nil }
        let headings = blocks[...i].reversed().first { $0.html.hasPrefix("<h") }
        return headings?.text
    }

    func shellHTML(doc: Doc?) -> String? {
        guard var body = bodyHTML else { return nil }
        if mode == .dual, let translation {
            body = ReaderContent.applyingReflowTranslation(body, translation: translation)
        }
        let isWeb = meta?.model == "web-import"
        return ReaderShellBridge.shell(doc: doc, body: "<div id=\"fl-body\">\(body)</div>",
                                       kicker: isWeb ? String(localized: "WEB ARCHIVE · ORIGINAL PAGE") : String(localized: "AI REFLOW · READING VERSION"),
                                       showAbstract: !isWeb)
    }

    func toggleHighlight(_ seg: Int) {
        if highlights.contains(seg) { highlights.remove(seg) } else { highlights.insert(seg) }
        UserDefaults.standard.set(highlights.sorted(), forKey: "v3.highlights.\(docId)")
    }

    // MARK: 生成与翻译（沿用现有 AI 重排 / 逐段翻译管线与缓存）

    func startGeneration(store: LibraryStore) {
        guard AIService.currentToken != nil else {
            job = AIJob()
            job.error = AIError.noToken.localizedDescription
            job.phase = .failed
            return
        }
        generating = true
        job = AIJob()
        Task { @MainActor in
            await AIService.reflow(id: docId, store: store, job: job)
            generating = false
            if job.phase == .done {
                meta = store.aiMeta[docId]
                if let raw = store.cachedHTML(docId) {
                    setBody(ReaderContent.prepare(raw, meta: meta, id: docId), store: store)
                    if mode == .orig { mode = .reflow }
                }
                store.toast(String(localized: "Reflow finished and cached on this device"), kind: .success)
            }
        }
    }

    func ensureTranslation(store: LibraryStore, force: Bool = false) {
        guard mode == .dual, let bodyHTML, let meta, !translating else { return }
        if translation != nil && !force { return }
        guard AIService.currentToken != nil else {
            translationError = AIError.noToken
            return
        }
        translating = true
        translationError = nil
        Task { @MainActor in
            defer { translating = false }
            do {
                translation = try await AIService.translateReflow(id: docId, html: bodyHTML, meta: meta, store: store, useCache: !force)
            } catch {
                translationError = error
            }
        }
    }
}

/// 左栏正文：原文（PDF）或重排 / 对照（网页）
struct ReaderLeftContent: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var state: ReaderDocState
    let bridge: ReaderCaptureBridge
    /// PDF 选区菜单（G-15）
    var onPDFAction: (CapturePDFView.Action, String, Int) -> Void

    var body: some View {
        let doc = store.data.docs[state.docId]
        switch state.mode {
        case .orig:
            CapturePDFRepresentable(url: store.pdfURL(state.docId), nav: state.pdfNav, page: $state.page,
                                    paper: state.prefs.paper, colorScheme: colorScheme, onAction: onPDFAction)
        case .reflow, .dual:
            if let html = state.shellHTML(doc: doc) {
                ReaderWebView(
                    html: html, prefs: state.prefs, figsRoot: store.figsDir,
                    onOpenPDF: { _, p in
                        state.pdfNav = PDFNavRequest(page: p, token: state.pdfNav.token + 1)
                        state.mode = .orig
                    },
                    colorScheme: colorScheme, initialOffset: nil,
                    onOffset: { _ in },
                    onProgress: { store.setProgress(state.docId, $0) },
                    onReady: {},
                    capture: bridge
                )
                .overlay(alignment: .top) {
                    if state.mode == .dual && (state.translating || state.translationError != nil) {
                        translationStatus.padding(.top, 8)
                    }
                }
            } else {
                reflowMissing
            }
        }
    }

    @ViewBuilder
    private var translationStatus: some View {
        Group {
            if state.translating {
                Label("AI is translating…", systemImage: "character.book.closed").font(.footnote)
            } else if let err = state.translationError {
                if case AIError.noToken = err {
                    AIKeyLine(action: String(localized: "Translation"))
                } else {
                    AIFailLine(action: String(localized: "Translation"), message: err.localizedDescription) {
                        state.ensureTranslation(store: store, force: true)
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 36)
        .v3Glass(in: Capsule())
    }

    /// 还没有 AI 重排：沿用现有「AI重排」生成（缓存后零 token）
    private var reflowMissing: some View {
        VStack(spacing: 12) {
            if state.generating {
                ProgressView()
                Text(progressText).font(.subheadline).foregroundStyle(V3.label2)
            } else {
                Image(systemName: "sparkles").font(.v3(34)).foregroundStyle(V3.tint)
                Text("Not reflowed yet").font(.title3.weight(.semibold))
                if state.job.phase == .failed, let err = state.job.error {
                    if AIService.currentToken == nil {
                        AIKeyLine(action: String(localized: "Reflow"))
                    } else {
                        AIFailLine(action: String(localized: "Reflow"), message: err) { state.startGeneration(store: store) }
                    }
                } else {
                    Text("Use “AI Reflow” to generate a readable version. Reading a cached version uses no tokens.")
                        .font(.subheadline).foregroundStyle(V3.label2).multilineTextAlignment(.center)
                    Button { state.startGeneration(store: store) } label: { Label("AI reflow", systemImage: "sparkles") }
                        .buttonStyle(V3ButtonStyle(filled: true))
                }
            }
        }
        .padding(30)
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var progressText: String {
        let j = state.job
        if j.chunkTotal > 0 { return String(localized: "AI reflow \(j.chunkDone)/\(j.chunkTotal)") }
        return String(localized: "AI reflow in progress…")
    }
}

// MARK: - G-15 PDF 原文选区菜单

final class CapturePDFView: PDFView {
    enum Action { case highlight, capture, translate, ask }
    var onAction: ((Action, String, Int) -> Void)?

    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard let sel = currentSelection, let text = sel.string, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let tint = UIColor(V3.tint)
        func item(_ title: String, _ icon: String, _ a: Action, tinted: Bool = false) -> UIAction {
            let image = UIImage(systemName: icon).map { tinted ? $0.withTintColor(tint, renderingMode: .alwaysOriginal) : $0 }
            return UIAction(title: title, image: image) { [weak self] _ in self?.fire(a) }
        }
        let menu = UIMenu(options: .displayInline, children: [
            item(String(localized: "Highlight"), "highlighter", .highlight),
            item(String(localized: "Save to cards"), "note.text", .capture, tinted: true),
            item(String(localized: "Translation"), "character.book.closed", .translate),
            item(String(localized: "Ask AI"), "sparkles", .ask),
        ])
        builder.insertSibling(menu, afterMenu: .standardEdit)
    }

    private func fire(_ a: Action) {
        guard let sel = currentSelection, let text = sel.string else { return }
        let page = sel.pages.first.flatMap { p in document.map { $0.index(for: p) + 1 } } ?? 1
        if a == .highlight {
            for p in sel.pages {
                for line in sel.selectionsByLine() where line.pages.contains(p) {
                    let ann = PDFAnnotation(bounds: line.bounds(for: p), forType: .highlight, withProperties: nil)
                    ann.color = UIColor(red: 1, green: 214 / 255, blue: 10 / 255, alpha: 0.45)
                    p.addAnnotation(ann)
                }
            }
            clearSelection()
        }
        onAction?(a, text.replacingOccurrences(of: "\n", with: " "), page)
    }
}

struct CapturePDFRepresentable: UIViewRepresentable {
    let url: URL
    var nav: PDFNavRequest
    @Binding var page: Int
    var paper: ReaderPaper
    var colorScheme: ColorScheme
    var onAction: (CapturePDFView.Action, String, Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> CapturePDFView {
        let v = CapturePDFView()
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        v.displayDirection = .vertical
        v.pageShadowsEnabled = false
        v.backgroundColor = UIColor(paper.color(colorScheme))
        v.document = PDFDocument(url: url)
        v.onAction = onAction
        context.coordinator.view = v
        context.coordinator.lastNav = nav
        let start = nav.page
        DispatchQueue.main.async { PDFKitView.go(v, to: start) }
        return v
    }

    func updateUIView(_ v: CapturePDFView, context: Context) {
        context.coordinator.parent = self
        v.onAction = onAction
        v.backgroundColor = UIColor(paper.color(colorScheme))
        if nav != context.coordinator.lastNav {
            context.coordinator.lastNav = nav
            PDFKitView.go(v, to: nav.page)
        }
    }

    final class Coordinator: NSObject {
        var parent: CapturePDFRepresentable
        weak var view: PDFView?
        var lastNav = PDFNavRequest(page: 1, token: 0)
        private var observer: NSObjectProtocol?

        init(_ parent: CapturePDFRepresentable) {
            self.parent = parent
            super.init()
            observer = NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: nil, queue: .main) { [weak self] note in
                guard let self, let v = note.object as? PDFView, v === self.view,
                      let p = v.currentPage, let d = v.document else { return }
                let idx = d.index(for: p) + 1
                DispatchQueue.main.async { if self.parent.page != idx { self.parent.page = idx } }
            }
        }

        deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
    }
}
