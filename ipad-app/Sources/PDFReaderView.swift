import SwiftUI
import PDFKit

struct PDFNavRequest: Equatable {
    var page: Int
    var token: Int
}

private enum ReadingMode: String, CaseIterable, Identifiable {
    case original, translated
    var id: String { rawValue }
    var title: String {
        switch self {
        case .original: return String(localized: "Original PDF")
        case .translated: return String(localized: "AI side by side")
        }
    }
}

struct PDFKitView: UIViewRepresentable {
    let url: URL
    var nav: PDFNavRequest
    @Binding var currentPage: Int
    @Binding var totalPages: Int
    var paper: ReaderPaper
    var colorScheme: ColorScheme

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.displayBox = .mediaBox
        pdfView.backgroundColor = UIColor(paper.color(colorScheme))
        pdfView.pageShadowsEnabled = false
        pdfView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        pdfView.document = PDFDocument(url: url)
        context.coordinator.pdfView = pdfView
        context.coordinator.lastNav = nav
        let initialPage = currentPage
        DispatchQueue.main.async {
            totalPages = pdfView.document?.pageCount ?? 0
            currentPage = initialPage
            Self.go(pdfView, to: initialPage)
        }
        return pdfView
    }

    func updateUIView(_ pdfView: PDFView, context: Context) {
        pdfView.backgroundColor = UIColor(paper.color(colorScheme))
        if nav != context.coordinator.lastNav {
            context.coordinator.lastNav = nav
            Self.go(pdfView, to: nav.page)
        }
    }

    static func go(_ pdfView: PDFView, to page: Int) {
        guard let doc = pdfView.document, doc.pageCount > 0 else { return }
        let idx = max(0, min(page - 1, doc.pageCount - 1))
        guard let target = doc.page(at: idx), pdfView.currentPage != target else { return }
        pdfView.go(to: target)
    }

    final class Coordinator: NSObject {
        var parent: PDFKitView
        weak var pdfView: PDFView?
        var lastNav = PDFNavRequest(page: 1, token: 0)
        private var observer: NSObjectProtocol?

        init(_ parent: PDFKitView) {
            self.parent = parent
            super.init()
            observer = NotificationCenter.default.addObserver(
                forName: .PDFViewPageChanged, object: nil, queue: .main
            ) { [weak self] note in
                guard let self, let view = note.object as? PDFView, view === self.pdfView,
                      let page = view.currentPage, let doc = view.document else { return }
                let idx = doc.index(for: page) + 1
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.parent.currentPage != idx else { return }
                    self.parent.currentPage = idx
                }
            }
        }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }
    }
}

struct PDFReaderView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.colorScheme) private var colorScheme
    let target: PDFTarget
    var onBackToDetail: (() -> Void)? = nil

    @State private var page = 1
    @State private var total = 0
    @State private var nav: PDFNavRequest
    @State private var readingMode: ReadingMode
    @State private var prefs = ReaderPrefs.load(defaultWide: UIDevice.current.userInterfaceIdiom == .pad)
    @State private var translationEnabled: Bool
    @State private var showThumbs = true
    @State private var thumbs: [Int: UIImage] = [:]
    @State private var showShare = false
    @State private var showSettings = false
    @State private var aiTarget: AITarget?
    @State private var jump = ""
    @State private var showJumpAlert = false

    private var compact: Bool { hSize == .compact }

    init(target: PDFTarget, onBackToDetail: (() -> Void)? = nil) {
        self.target = target
        self.onBackToDetail = onBackToDetail
        _nav = State(initialValue: PDFNavRequest(page: target.page, token: 0))
        _page = State(initialValue: target.page)
        // 「阅读 PDF 原文」入口强制原文；通用入口只读取 PDF 自己的翻译偏好
        let enabled = target.originalOnly ? false : UserDefaults.standard.bool(forKey: "readerTranslation.pdf.\(target.id)")
        _translationEnabled = State(initialValue: enabled)
        _readingMode = State(initialValue: enabled ? .translated : .original)
    }

    private var doc: Doc? { store.data.docs[target.id] }
    private var translationKey: String { "readerTranslation.pdf.\(target.id)" }
    private var translationTarget: PageTranslateTarget { PageTranslateTarget(docId: target.id, page: page) }

    var body: some View {
        VStack(spacing: 0) {
            head
            readerContent
            if showThumbs && readingMode == .original {
                Divider()
                thumbStrip
            }
            Divider()
            foot
        }
        .background(prefs.paper.color(colorScheme))
        .onAppear { store.markOpened(target.id) }
        .onChange(of: translationEnabled) { _, enabled in
            UserDefaults.standard.set(enabled, forKey: translationKey)
            readingMode = enabled ? .translated : .original
        }
        .onChange(of: page) { _, _ in recordProgress() }
        .onChange(of: total) { _, _ in recordProgress() }
        .task(id: target.id) {
            guard let pdf = PDFDocument(url: store.pdfURL(target.id)) else { return }
            total = pdf.pageCount
            for p in 1...pdf.pageCount {
                thumbs[p] = pdf.page(at: p - 1)?.thumbnail(of: CGSize(width: 92, height: 124), for: .mediaBox)
                await Task.yield()
            }
        }
        .alert("Go to page", isPresented: $showJumpAlert) {
            TextField("Page number (1–\(max(total, 1)))", text: $jump)
            Button("Go") { jumpSubmit() }
            Button("Cancel", role: .cancel) { jump = "" }
        } message: {
            Text("Enter a page number. This document has \(max(total, 1)) pages.")
        }
        .fullScreenCover(item: $aiTarget) { t in
            AIReaderView(id: t.id, onBackToDetail: onBackToDetail)
        }
        .sheet(isPresented: $showSettings) {
            ReaderSettingsSheet(
                prefs: $prefs,
                translationEnabled: $translationEnabled,
                cacheStatus: store.aiMeta[target.id] != nil ? String(localized: "AI reflow cached") : nil,
                typographyNote: String(localized: "Text size applies to the AI reflow version"),
                onOpenReflow: openReflow,
                shareTitle: String(localized: "Share PDF"),
                onShare: shareFromSettings,
                thumbnails: $showThumbs
            )
        }
        .sheet(isPresented: $showShare) { ShareSheet(items: [store.pdfURL(target.id)]) }
    }

    @ViewBuilder
    private var readerContent: some View {
        switch readingMode {
        case .original:
            pdfPane
        case .translated:
            if compact {
                PageTranslateView(target: translationTarget, includeOriginal: true, paper: prefs.paper)
                    .id(translationTarget.id)
            } else {
                GeometryReader { geometry in
                    HStack(spacing: 0) {
                        pdfPane
                            .frame(width: geometry.size.width * 0.58)
                        Rectangle().fill(Ink.lineStrong).frame(width: 0.5)
                        PageTranslateView(target: translationTarget, includeOriginal: false, paper: prefs.paper)
                            .frame(width: geometry.size.width * 0.42)
                            .id(translationTarget.id)
                    }
                }
            }
        }
    }

    private var pdfPane: some View {
        PDFKitView(
            url: store.pdfURL(target.id),
            nav: nav,
            currentPage: $page,
            totalPages: $total,
            paper: prefs.paper,
            colorScheme: colorScheme
        )
        .frame(maxWidth: prefs.wide ? .infinity : 820)
        .frame(maxHeight: .infinity)
        // PDF 页面本身是白色，用正片叠底把所选纸张色染上去，浅色外观下才启用
        .overlay {
            if colorScheme == .light {
                prefs.paper.color(.light)
                    .blendMode(.multiply)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityLabel("Original PDF reading area")
    }

    private var head: some View {
        ReaderBar(
            onBack: closeReader,
            onSettings: { showSettings = true },
            title: TitleCleanup.clean(doc?.title ?? "")
        )
    }

    private func closeReader() {
        if let onBackToDetail { onBackToDetail() } else { dismiss() }
    }

    private func recordProgress() {
        guard total > 0 else { return }
        store.setProgress(target.id, Double(page) / Double(total))
    }

    private func openReflow() {
        showSettings = false
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 380_000_000)
            aiTarget = AITarget(id: target.id)
        }
    }

    private func shareFromSettings() {
        showSettings = false
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 380_000_000)
            showShare = true
        }
    }

    private func goPage(_ p: Int) {
        let clamped = max(1, min(max(total, 1), p))
        page = clamped
        nav = PDFNavRequest(page: clamped, token: nav.token + 1)
    }

    private var thumbStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(1...max(total, 1), id: \.self) { p in
                        Button { goPage(p) } label: {
                            VStack(spacing: 3) {
                                if let img = thumbs[p] {
                                    Image(uiImage: img)
                                        .resizable()
                                        .aspectRatio(contentMode: .fit)
                                        .frame(width: 44, height: 60)
                                        .background(Color.white)
                                        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                                } else {
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(Ink.bg3)
                                        .frame(width: 44, height: 60)
                                }
                                Text("\(p)")
                                    .font(.caption.weight(.medium).monospacedDigit())
                                    .foregroundStyle(p == page ? Ink.gold : Ink.faint)
                            }
                            .padding(5)
                            .background(p == page ? Ink.bg3 : Color.clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .id(p)
                        .accessibilityLabel("Thumbnail, page \(p)")
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
            }
            .frame(height: 92)
            .background(Ink.bg1)
            .onChange(of: page) { _, new in
                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(new, anchor: .center) }
            }
        }
    }

    private var foot: some View {
        HStack(spacing: 12) {
            Button { goPage(page - 1) } label: { Image(systemName: "chevron.left") }
                .buttonStyle(QuietButtonStyle())
                .disabled(page <= 1)
                .accessibilityLabel("Previous page")
            Text("Page \(page) of \(max(total, 1))")
                .font(.subheadline.weight(.medium).monospacedDigit())
                .foregroundStyle(Ink.inkDim)
            Button { goPage(page + 1) } label: { Image(systemName: "chevron.right") }
                .buttonStyle(QuietButtonStyle())
                .disabled(page >= total)
                .accessibilityLabel("Next page")
            if total > 1 && !compact {
                Slider(
                    value: Binding(
                        get: { Double(min(page, total)) },
                        set: { goPage(Int($0.rounded())) }
                    ),
                    in: 1...Double(total),
                    step: 1
                )
                .tint(Ink.gold)
            } else if !compact {
                Spacer()
            }
            if !compact {
                TextField("Page number", text: $jump)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.plain)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Ink.ink)
                    .frame(width: 56, height: Design.minTap)
                    .padding(.horizontal, 10)
                    .background(Ink.bg3, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .onSubmit { jumpSubmit() }
                Button("Go") { jumpSubmit() }
                    .buttonStyle(QuietButtonStyle())
            } else {
                Spacer()
                Menu {
                    Button { showJumpAlert = true } label: { Label("Go to page…", systemImage: "arrow.right.circle") }
                    Button { showThumbs.toggle() } label: {
                        Label(showThumbs ? "Hide thumbnails" : "Show thumbnails", systemImage: "rectangle.split.3x1")
                    }
                    Button { showShare = true } label: { Label("Share PDF", systemImage: "square.and.arrow.up") }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .foregroundStyle(Ink.inkDim)
                        .frame(width: Design.minTap, height: Design.minTap)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("More page controls")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(.regularMaterial)
    }

    private func jumpSubmit() {
        if let p = Int(jump) { goPage(p) }
        jump = ""
    }
}
