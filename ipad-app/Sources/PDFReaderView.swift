import SwiftUI
import PDFKit

struct PDFNavRequest: Equatable {
    var page: Int
    var token: Int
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
        pdfView.backgroundColor = UIColor(Ink.bg0)
        pdfView.pageShadowsEnabled = false
        pdfView.document = PDFDocument(url: url)
        context.coordinator.pdfView = pdfView
        context.coordinator.lastNav = nav
        DispatchQueue.main.async {
            totalPages = pdfView.document?.pageCount ?? 0
            currentPage = nav.page
            Self.go(pdfView, to: nav.page)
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
                guard let self, let view = note.object as? PDFView,
                      let page = view.currentPage,
                      let doc = view.document else { return }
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
    @State private var showThumbs = true
    @State private var thumbs: [Int: UIImage] = [:]
    @State private var showShare = false
    @State private var aiTarget: AITarget?
    @State private var pageTranslateTarget: PageTranslateTarget?
    @State private var jump = ""
    @State private var showJumpAlert = false

    private var compact: Bool { hSize == .compact }

    init(target: PDFTarget) {
        self.target = target
        _nav = State(initialValue: PDFNavRequest(page: target.page, token: 0))
        _page = State(initialValue: target.page)
    }

    private var doc: Doc? { store.data.docs[target.id] }

    var body: some View {
        VStack(spacing: 0) {
            head
            Divider().overlay(Ink.line)
            PDFKitView(
                url: store.pdfURL(target.id),
                nav: nav,
                currentPage: $page,
                totalPages: $total
            )
            if showThumbs {
                Divider().overlay(Ink.line)
                thumbStrip
            }
            Divider().overlay(Ink.line)
            foot
        }
        .background(Ink.bg0)
        .task(id: target.id) {
            guard let doc = PDFDocument(url: store.pdfURL(target.id)) else { return }
            for p in 1...doc.pageCount {
                thumbs[p] = doc.page(at: p - 1)?.thumbnail(of: CGSize(width: 92, height: 124), for: .mediaBox)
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
        .fullScreenCover(item: $pageTranslateTarget) { t in
            PageTranslateView(target: t)
        }
        .sheet(isPresented: $showShare) { ShareSheet(items: [store.pdfURL(target.id)]) }
    }

    /// 翻译本页入口（iPad 直接按钮 / 窄屏菜单项共用）
    private func openPageTranslate() {
        pageTranslateTarget = PageTranslateTarget(docId: target.id, page: page)
    }

    private var head: some View {
        HStack(spacing: 12) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Ink.inkDim)
                    .frame(width: 32, height: 32)
                    .background(Ink.bg3, in: Circle())
                    .overlay(Circle().strokeBorder(Ink.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭 PDF 阅读")
            VStack(alignment: .leading, spacing: 2) {
                Text(doc?.title ?? target.id)
                    .font(Serif.font(15, weight: .semibold))
                    .foregroundStyle(Ink.ink)
                    .lineLimit(1)
                Text("PDF 原文 · \(total) 页")
                    .font(.system(size: 11))
                    .foregroundStyle(Ink.muted)
            }
            Spacer()
            if compact {
                Button {
                    openPageTranslate()
                } label: {
                    Label("翻译本页", systemImage: "character.book.closed")
                }
                .buttonStyle(QuietButtonStyle())
                Button {
                    aiTarget = AITarget(id: target.id)
                } label: {
                    Label(store.aiMeta[target.id] != nil ? "读重排版" : "AI 阅读", systemImage: "sparkles")
                }
                .buttonStyle(CyanButtonStyle())
                Menu {
                    Button { showThumbs.toggle() } label: {
                        Label(showThumbs ? "隐藏缩略图" : "显示缩略图", systemImage: "rectangle.split.3x1")
                    }
                    Button { showShare = true } label: {
                        Label("分享 PDF", systemImage: "square.and.arrow.up")
                    }
                    Button { openPageTranslate() } label: {
                        Label("翻译本页（左右对照）", systemImage: "character.book.closed")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 18))
                        .foregroundStyle(Ink.inkDim)
                        .frame(width: 32, height: 32)
                }
                .accessibilityLabel("更多操作")
            } else {
                Button {
                    showThumbs.toggle()
                } label: {
                    Image(systemName: "rectangle.split.3x1")
                        .font(.system(size: 14))
                        .foregroundStyle(showThumbs ? Ink.gold : Ink.muted)
                        .frame(width: 32, height: 32)
                        .background(Ink.bg3, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Ink.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("缩略图栏")
                Button {
                    showShare = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 14))
                        .foregroundStyle(Ink.muted)
                        .frame(width: 32, height: 32)
                        .background(Ink.bg3, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Ink.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("分享 PDF")
                Button {
                    aiTarget = AITarget(id: target.id)
                } label: {
                    Label(store.aiMeta[target.id] != nil ? "读重排版" : "AI 阅读", systemImage: "sparkles")
                }
                .buttonStyle(CyanButtonStyle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Ink.bg1)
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
                        Button {
                            goPage(p)
                        } label: {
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
                                    .font(.system(size: 9, weight: .medium).monospacedDigit())
                                    .foregroundStyle(p == page ? Ink.gold : Ink.faint)
                            }
                            .padding(5)
                            .background(p == page ? Ink.bg3 : Color.clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(p == page ? Ink.gold.opacity(0.5) : Color.clear, lineWidth: 1)
                            )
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
            Button {
                goPage(page - 1)
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(QuietButtonStyle())
            .disabled(page <= 1)
            .accessibilityLabel("上一页")
            Text("第 \(page) / \(max(total, 1)) 页")
                .font(.system(size: 13, weight: .medium).monospacedDigit())
                .foregroundStyle(Ink.inkDim)
            Button {
                goPage(page + 1)
            } label: {
                Image(systemName: "chevron.right")
            }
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
                    .font(.system(size: 13).monospacedDigit())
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
                    Button { showJumpAlert = true } label: {
                        Label("跳转到指定页…", systemImage: "arrow.right.circle")
                    }
                    Button { showThumbs.toggle() } label: {
                        Label(showThumbs ? "隐藏缩略图" : "显示缩略图", systemImage: "rectangle.split.3x1")
                    }
                    Button { showShare = true } label: {
                        Label("分享 PDF", systemImage: "square.and.arrow.up")
                    }
                    Button { openPageTranslate() } label: {
                        Label("翻译本页（左右对照）", systemImage: "character.book.closed")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 18))
                        .foregroundStyle(Ink.inkDim)
                        .frame(width: 32, height: 32)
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