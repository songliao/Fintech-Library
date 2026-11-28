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
        case .original: return "PDF 原文"
        case .translated: return "AI 对照"
        }
    }
}

struct PDFKitView: UIViewRepresentable {
    let url: URL
    var nav: PDFNavRequest
    @Binding var currentPage: Int
    @Binding var totalPages: Int

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.displayBox = .mediaBox
        pdfView.backgroundColor = UIColor(Ink.bg0)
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
                if self.parent.currentPage != idx { self.parent.currentPage = idx }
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
    let target: PDFTarget

    @State private var page = 1
    @State private var total = 0
    @State private var nav: PDFNavRequest
    @State private var readingMode: ReadingMode = .original
    @State private var showThumbs = true
    @State private var thumbs: [Int: UIImage] = [:]
    @State private var showShare = false
    @State private var showSettings = false
    @State private var aiTarget: AITarget?
    @State private var jump = ""
    @State private var showJumpAlert = false

    private var compact: Bool { hSize == .compact }

    init(target: PDFTarget) {
        self.target = target
        _nav = State(initialValue: PDFNavRequest(page: target.page, token: 0))
        _page = State(initialValue: target.page)
    }

    private var doc: Doc? { store.data.docs[target.id] }
    private var translationTarget: PageTranslateTarget { PageTranslateTarget(docId: target.id, page: page) }

    var body: some View {
        VStack(spacing: 0) {
            head
            Rectangle().fill(Ink.line).frame(height: 1)
            readerContent
            if showThumbs && readingMode == .original {
                Rectangle().fill(Ink.line).frame(height: 1)
                thumbStrip
            }
            Rectangle().fill(Ink.line).frame(height: 1)
            foot
        }
        .background(Ink.bg0)
        .task(id: target.id) {
            guard let pdf = PDFDocument(url: store.pdfURL(target.id)) else { return }
            total = pdf.pageCount
            for p in 1...pdf.pageCount {
                thumbs[p] = pdf.page(at: p - 1)?.thumbnail(of: CGSize(width: 92, height: 124), for: .mediaBox)
                await Task.yield()
            }
        }
        .alert("跳转到指定页", isPresented: $showJumpAlert) {
            TextField("页码（1-\(max(total, 1))）", text: $jump)
            Button("跳转") { jumpSubmit() }
            Button("取消", role: .cancel) { jump = "" }
        } message: {
            Text("输入页码后跳转，当前共 \(max(total, 1)) 页")
        }
        .fullScreenCover(item: $aiTarget) { t in AIReaderView(id: t.id) }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showShare) { ShareSheet(items: [store.pdfURL(target.id)]) }
    }

    @ViewBuilder
    private var readerContent: some View {
        switch readingMode {
        case .original:
            pdfPane
        case .translated:
            if compact {
                PageTranslateView(target: translationTarget, includeOriginal: true)
                    .id(translationTarget.id)
            } else {
                GeometryReader { geometry in
                    HStack(spacing: 0) {
                        pdfPane
                            .frame(width: geometry.size.width * 0.58)
                        Rectangle().fill(Ink.lineStrong).frame(width: 1)
                        PageTranslateView(target: translationTarget, includeOriginal: false)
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
            totalPages: $total
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityLabel("PDF 原文阅读区")
    }

    private var head: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                closeButton
                VStack(alignment: .leading, spacing: 3) {
                    Text(doc?.title ?? target.id)
                        .font(Serif.font(15, weight: .semibold))
                        .foregroundStyle(Ink.ink)
                        .lineLimit(1)
                    Text("PDF 原文 · \(total) 页")
                        .font(.caption)
                        .foregroundStyle(Ink.muted)
                }
                Spacer(minLength: 8)
                if compact {
                    Button { aiTarget = AITarget(id: target.id) } label: {
                        Image(systemName: "sparkles")
                            .font(.body.weight(.medium))
                            .foregroundStyle(Ink.cyan)
                            .frame(width: 34, height: 34)
                            .background(Ink.cyan.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(store.aiMeta[target.id] != nil ? "读重排版" : "AI 重排")
                    Menu {
                        Button { showThumbs.toggle() } label: {
                            Label(showThumbs ? "隐藏缩略图" : "显示缩略图", systemImage: "rectangle.split.3x1")
                        }
                        Button { showShare = true } label: { Label("分享 PDF", systemImage: "square.and.arrow.up") }
                        Button { showSettings = true } label: { Label("AI 模型设置", systemImage: "gearshape") }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.title3)
                            .foregroundStyle(Ink.inkDim)
                            .frame(width: 34, height: 34)
                    }
                    .accessibilityLabel("更多阅读操作")
                } else {
                    modePicker.frame(width: 220)
                    toolButton(showThumbs ? "rectangle.split.3x1.fill" : "rectangle.split.3x1", label: "缩略图栏") { showThumbs.toggle() }
                    Button { aiTarget = AITarget(id: target.id) } label: {
                        Label(store.aiMeta[target.id] != nil ? "读重排版" : "AI 重排", systemImage: "sparkles")
                    }
                    .buttonStyle(CyanButtonStyle())
                    Button { showShare = true } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .buttonStyle(QuietButtonStyle())
                    .accessibilityLabel("分享 PDF")
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            if compact {
                HStack(spacing: 12) {
                    modePicker
                    Spacer()
                    Text("\(page) / \(max(total, 1))")
                        .font(.caption.weight(.medium).monospacedDigit())
                        .foregroundStyle(Ink.faint)
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
            }
        }
        .padding(.bottom, 10)
        .background(Ink.bg1)
    }

    private var modePicker: some View {
        Picker("阅读模式", selection: $readingMode) {
            ForEach(ReadingMode.allCases) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .tint(Ink.gold)
    }

    private var closeButton: some View {
        Button { dismiss() } label: {
            Image(systemName: "xmark")
                .font(.caption.weight(.bold))
                .foregroundStyle(Ink.inkDim)
                .frame(width: 34, height: 34)
                .background(Ink.bg3, in: Circle())
                .overlay(Circle().strokeBorder(Ink.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("关闭 PDF 阅读")
    }

    private func toolButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Ink.inkDim)
                .frame(width: 34, height: 34)
                .background(Ink.bg3, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Ink.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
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
                                    .font(.caption2.weight(.medium).monospacedDigit())
                                    .foregroundStyle(p == page ? Ink.gold : Ink.faint)
                            }
                            .padding(5)
                            .background(p == page ? Ink.bg3 : Color.clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(p == page ? Ink.gold.opacity(0.5) : Color.clear, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .id(p)
                        .accessibilityLabel("缩略图 第 \(p) 页")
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
                .accessibilityLabel("上一页")
            Text("第 \(page) / \(max(total, 1)) 页")
                .font(.subheadline.weight(.medium).monospacedDigit())
                .foregroundStyle(Ink.inkDim)
            Button { goPage(page + 1) } label: { Image(systemName: "chevron.right") }
                .buttonStyle(QuietButtonStyle())
                .disabled(page >= total)
                .accessibilityLabel("下一页")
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
                TextField("页码", text: $jump)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.plain)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Ink.ink)
                    .frame(width: 56)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Ink.bg3, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Ink.line, lineWidth: 1))
                    .onSubmit { jumpSubmit() }
                Button("跳转") { jumpSubmit() }
                    .buttonStyle(QuietButtonStyle())
            } else {
                Spacer()
                Menu {
                    Button { showJumpAlert = true } label: { Label("跳转到指定页…", systemImage: "arrow.right.circle") }
                    Button { showThumbs.toggle() } label: {
                        Label(showThumbs ? "隐藏缩略图" : "显示缩略图", systemImage: "rectangle.split.3x1")
                    }
                    Button { showShare = true } label: { Label("分享 PDF", systemImage: "square.and.arrow.up") }
                    Button { showSettings = true } label: { Label("AI 模型设置", systemImage: "gearshape") }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .foregroundStyle(Ink.inkDim)
                        .frame(width: 34, height: 34)
                }
                .accessibilityLabel("更多翻页操作")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(Ink.bg1)
    }

    private func jumpSubmit() {
        if let p = Int(jump) { goPage(p) }
        jump = ""
    }
}
