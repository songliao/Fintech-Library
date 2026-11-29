import SwiftUI

struct AIReaderView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    let id: String
    var reformat = false
    var onBackToDetail: (() -> Void)? = nil

    init(id: String, reformat: Bool = false, onBackToDetail: (() -> Void)? = nil) {
        self.id = id
        self.reformat = reformat
        self.onBackToDetail = onBackToDetail
    }

    @State private var prefs = ReaderPrefs.load(defaultWide: UIDevice.current.userInterfaceIdiom == .pad)
    @State private var bodyHTML: String?
    @State private var webReady = false
    @State private var meta: AICacheMeta?
    @State private var cached = false
    @State private var job = AIJob()
    @State private var generating = false
    @State private var showSettings = false
    @State private var showModelSettings = false
    @State private var showRegen = false
    @State private var shareURL: URL?
    @State private var pdfTarget: PDFTarget?
    @State private var task: Task<Void, Never>?
    @State private var translationTask: Task<Void, Never>?
    @State private var translationEnabled = false
    @State private var translation: AIService.ReflowTranslation?
    @State private var translationBusy = false
    @State private var translationError: String?
    @State private var generationStart: Date?
    @State private var headHeight: CGFloat = 58
    @State private var chromeHidden = false
    @State private var lastChromeChange: Date = .distantPast

    private var doc: Doc? { store.data.docs[id] }
    /// 与 PDF 阅读器分开存储：AI 重排里开过翻译，不应让「PDF 原文」自动进入对照模式
    private var translationKey: String { "readerTranslation.reflow.\(id)" }
    private var displayBodyHTML: String? {
        guard let bodyHTML else { return nil }
        guard translationEnabled, let translation else { return bodyHTML }
        return ReaderContent.applyingReflowTranslation(bodyHTML, translation: translation)
    }
    private var progressKey: String? {
        guard let meta else { return nil }
        return "readerProgress.\(id).\(meta.v).\(Int(meta.createdAt))"
    }
    private var restoreOffset: Double? {
        guard let progressKey else { return nil }
        return UserDefaults.standard.object(forKey: progressKey) as? Double
    }
    private var shellHTML: String {
        ReaderShellBridge.shell(doc: doc, body: displayBodyHTML ?? "")
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                head
                ZStack {
                    if bodyHTML != nil {
                        ReaderWebView(
                            html: shellHTML,
                            prefs: prefs,
                            figsRoot: store.figsDir,
                            onOpenPDF: { pid, page in pdfTarget = PDFTarget(id: pid, page: page, originalOnly: true) },
                            colorScheme: colorScheme,
                            initialOffset: restoreOffset,
                            onOffset: saveOffset,
                            onProgress: { store.setProgress(id, $0) },
                            onScrollDirection: handleScrollDirection,
                            onReady: { webReady = true }
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .ignoresSafeArea(edges: chromeHidden ? [.top, .bottom] : [.bottom])
                        .onChange(of: shellHTML) { _, _ in webReady = false }
                    } else {
                        ReaderShellBridge.placeholder(doc: doc, paper: prefs.paper, colorScheme: colorScheme)
                    }
                    if bodyHTML != nil && !webReady { readerLoading }
                    if generating { progressCard }
                    if job.phase == .failed { errorCard }
                    if translationBusy { translationProgress }
                }
            }
            if chromeHidden {
                ReaderBar(onBack: closeReader, onSettings: { showSettings = true }, floating: true)
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .background(prefs.paper.color(colorScheme))
        .onAppear {
            store.markOpened(id)
            open()
        }
        .onDisappear {
            task?.cancel()
            translationTask?.cancel()
        }
        .onChange(of: translationEnabled) { _, enabled in
            UserDefaults.standard.set(enabled, forKey: translationKey)
            if enabled {
                startTranslation()
            } else {
                translationTask?.cancel()
                translation = nil
                translationBusy = false
                translationError = nil
            }
        }
        .onKeyPress(.init("h")) {
            setChromeHidden(!chromeHidden)
            return .handled
        }
        .fullScreenCover(item: $pdfTarget) { t in
            PDFReaderView(target: t, onBackToDetail: onBackToDetail)
        }
        .sheet(isPresented: $showSettings) {
            ReaderSettingsSheet(
                prefs: $prefs,
                translationEnabled: $translationEnabled,
                translationBusy: translationBusy,
                translationError: translationError,
                cacheStatus: cached && !generating ? "已缓存 · 零 token" : nil,
                onTranslationRetry: { startTranslation(force: true) },
                onReadPDF: openOriginalPDF,
                onRegenerate: requestRegeneration,
                shareTitle: "分享 HTML",
                onShare: shareFromSettings
            )
        }
        .sheet(isPresented: $showModelSettings) { SettingsView() }
        .sheet(isPresented: Binding(
            get: { shareURL != nil },
            set: { if !$0 { shareURL = nil } }
        )) {
            if let url = shareURL { ShareSheet(items: [url]) }
        }
        .confirmationDialog("重新生成重排版？", isPresented: $showRegen, titleVisibility: .visible) {
            Button("重新生成（消耗 token）", role: .destructive) {
                translationTask?.cancel()
                translation = nil
                translationBusy = false
                translationError = nil
                store.deleteCache(id)
                bodyHTML = nil
                meta = nil
                cached = false
                startGeneration()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将删除当前缓存并重新调用 \(AIService.provider.displayName)；阅读已有缓存不消耗 token。")
        }
    }

    // MARK: - 打开与生成

    private func open() {
        translationEnabled = UserDefaults.standard.bool(forKey: translationKey)
        if reformat {
            startGeneration()
            return
        }
        meta = store.aiMeta[id]
        if let raw = store.cachedHTML(id) {
            bodyHTML = ReaderContent.prepare(raw, meta: meta, id: id)
            cached = true
            if translationEnabled { startTranslation() }
        } else if !generating {
            startGeneration()
        }
    }

    private func startGeneration() {
        guard AIService.currentToken != nil else {
            job.error = "尚未配置 \(AIService.provider.displayName) API Key。请到设置中填入后重试。"
            job.phase = .failed
            return
        }
        generating = true
        generationStart = Date()
        job = AIJob()
        task?.cancel()
        task = Task { @MainActor in
            await AIService.reflow(id: id, store: store, job: job)
            generating = false
            if job.phase == .done {
                meta = store.aiMeta[id]
                if let raw = store.cachedHTML(id) {
                    bodyHTML = ReaderContent.prepare(raw, meta: meta, id: id)
                    cached = true
                    if translationEnabled { startTranslation() }
                }
                store.toast("重排完成，已缓存到本机", kind: .success)
            }
        }
    }

    private func setChromeHidden(_ hidden: Bool) {
        guard chromeHidden != hidden else { return }
        lastChromeChange = Date()
        withAnimation(.easeInOut(duration: 0.32)) { chromeHidden = hidden }
    }

    private func handleScrollDirection(_ scrollingUp: Bool) {
        guard Date().timeIntervalSince(lastChromeChange) > 0.6 else { return }
        setChromeHidden(scrollingUp)
    }

    private func saveOffset(_ value: Double) {
        guard let progressKey else { return }
        let defaults = UserDefaults.standard
        defaults.set(max(0, value), forKey: progressKey)
        let prefix = "readerProgress.\(id)."
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) && key != progressKey {
            defaults.removeObject(forKey: key)
        }
    }

    private func closeReader() {
        if let onBackToDetail { onBackToDetail() } else { dismiss() }
    }

    private func startTranslation(force: Bool = false) {
        translationTask?.cancel()
        guard translationEnabled, let bodyHTML, let meta else { return }
        if !force, let cached = AIService.loadReflowTranslation(id: id, meta: meta, store: store) {
            translation = cached
            translationBusy = false
            translationError = nil
            return
        }
        guard AIService.currentToken != nil else {
            translationBusy = false
            translationError = AIError.noToken.localizedDescription
            return
        }
        translationBusy = true
        translationError = nil
        translationTask = Task { @MainActor in
            do {
                let result = try await AIService.translateReflow(
                    id: id,
                    html: bodyHTML,
                    meta: meta,
                    store: store,
                    useCache: !force
                )
                translation = result
                translationBusy = false
                store.toast("AI 翻译完成，已缓存到本机", kind: .success)
            } catch is CancellationError {
                translationBusy = false
            } catch {
                translationBusy = false
                translationError = error.localizedDescription
            }
        }
    }

    private func openOriginalPDF() {
        showSettings = false
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 380_000_000)
            pdfTarget = PDFTarget(id: id, originalOnly: true)
        }
    }

    private func requestRegeneration() {
        guard !generating, bodyHTML != nil else { return }
        showSettings = false
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 380_000_000)
            showRegen = true
        }
    }

    private func shareFromSettings() {
        guard bodyHTML != nil, !generating else { return }
        showSettings = false
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 380_000_000)
            exportShare()
        }
    }

    private var translationProgress: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("AI 正在翻译重排版")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Ink.cyan)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .glassSurface(in: Capsule(), tint: Ink.cyan.opacity(0.12))
        .padding(.bottom, 18)
    }

    // MARK: - 顶栏

    private var head: some View {
        ReaderBar(onBack: closeReader, onSettings: { showSettings = true })
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: HeadHeightKey.self, value: proxy.size.height)
                }
            )
            .onPreferenceChange(HeadHeightKey.self) { headHeight = $0 }
            .frame(height: chromeHidden ? 0 : headHeight)
            .opacity(chromeHidden ? 0 : 1)
            .clipped()
            .accessibilityHidden(chromeHidden)
    }

    private var readerLoading: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)
                .tint(Ink.gold)
            Text("正在恢复阅读排版")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Ink.inkDim)
            Text("公式与图版将从本机缓存加载")
                .font(.caption)
                .foregroundStyle(Ink.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Ink.bg0)
        .accessibilityLabel("正在加载阅读内容")
    }

    // MARK: - 生成进度 / 错误

    private var progressCard: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.large)
                .tint(Ink.gold)
            Text("AI 重排中")
                .font(Serif.font(17, weight: .semibold))
                .foregroundStyle(Ink.ink)
            if let start = generationStart {
                let secs = Int(context.date.timeIntervalSince(start))
                Text("已用时 \(secs / 60) 分 \(secs % 60) 秒")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Ink.muted)
            }
            if let detail = job.detail {
                Text(detail)
                    .font(.caption.monospaced())
                    .foregroundStyle(Ink.cyan)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            VStack(alignment: .leading, spacing: 9) {
                stepRow(1, "提取 PDF 文本", done: job.phase != .extract, detail: job.chars > 0 ? "\(job.chars) 字符" : nil)
                stepRow(2, "分段重排", done: job.chunkTotal > 0 && job.chunkDone >= job.chunkTotal, detail: job.chunkTotal > 0 ? "\(job.chunkDone) / \(job.chunkTotal) 段" : nil)
                stepRow(3, "组装与图版渲染", done: job.phase == .done, detail: nil)
            }
            .frame(maxWidth: 280, alignment: .leading)
            Text("公式重建为 KaTeX · 图版保留原文页码")
                .font(.caption)
                .foregroundStyle(Ink.muted)
            Button("取消") {
                task?.cancel()
                generating = false
                job.phase = .idle
                closeReader()
            }
            .buttonStyle(QuietButtonStyle())
        }
        }
        .padding(28)
        .glassSurface(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func stepRow(_ n: Int, _ title: String, done: Bool, detail: String?) -> some View {
        HStack(spacing: 9) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.body)
                .foregroundStyle(done ? Ink.green : Ink.faint)
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(done ? Ink.inkDim : Ink.ink)
            Spacer()
            if let detail {
                Text(detail)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Ink.muted)
            }
        }
    }

    private var errorCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Ink.amber)
            Text("重排失败")
                .font(Serif.font(17, weight: .semibold))
                .foregroundStyle(Ink.ink)
            Text(job.error ?? "未知错误")
                .font(.subheadline)
                .foregroundStyle(Ink.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
            HStack(spacing: 10) {
                Button("重试") { startGeneration() }
                    .appProminentAction()
                if AIService.currentToken == nil {
                    Button("去设置 API Key") { showModelSettings = true }
                        .buttonStyle(CyanButtonStyle())
                }
                Button("返回", action: closeReader)
                    .buttonStyle(QuietButtonStyle())
            }
        }
        .padding(28)
        .glassSurface(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func exportShare() {
        guard let bodyHTML else { return }
        let html = ReaderContent.exportHTML(doc: doc, body: bodyHTML)
        let name = (doc?.title ?? "paper").replacingOccurrences(of: "[/\\\\:*?\"<>|]", with: "_", options: .regularExpression)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name + "-AI重排.html")
        try? html.write(to: url, atomically: true, encoding: .utf8)
        shareURL = url
    }
}

enum ReaderShellBridge {
    static func shell(doc: Doc?, body: String) -> String {
        ReaderContent.shell(doc: doc, body: body)
    }
    static func placeholder(doc: Doc?, paper: ReaderPaper, colorScheme: ColorScheme) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("AI REFLOW · 重排阅读版")
                    .font(.caption.weight(.semibold).monospaced())
                    .tracking(1.5)
                    .foregroundStyle(Ink.cyan)
                Text(doc?.title ?? "")
                    .font(Serif.font(26, weight: .bold))
                    .foregroundStyle(Ink.ink)
                if let authors = doc?.authorLine, !authors.isEmpty {
                    Text(authors)
                        .font(.subheadline)
                        .foregroundStyle(Ink.inkDim)
                }
            }
            .frame(maxWidth: UIDevice.current.userInterfaceIdiom == .pad ? 1080 : 760, alignment: .leading)
            .padding(.horizontal, UIDevice.current.userInterfaceIdiom == .pad ? 40 : 22)
            .padding(.top, 44)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(paper.color(colorScheme))
    }
}

struct HeadHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 110
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}