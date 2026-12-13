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

    private var doc: Doc? { store.data.docs[id] }
    /// 网页 / 公众号导入的文献：正文是抓取的原文，不是 AI 重排产物
    private var isWebImport: Bool { store.aiMeta[id]?.model == "web-import" }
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
        ReaderShellBridge.shell(
            doc: doc, body: displayBodyHTML ?? "",
            kicker: isWebImport ? String(localized: "WEB ARCHIVE · ORIGINAL PAGE") : String(localized: "AI REFLOW · READING VERSION"),
            showAbstract: !isWebImport
        )
    }

    var body: some View {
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
                        onReady: { webReady = true }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea(edges: .bottom)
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
        .fullScreenCover(item: $pdfTarget) { t in
            PDFReaderView(target: t, onBackToDetail: onBackToDetail)
        }
        .sheet(isPresented: $showSettings) {
            ReaderSettingsSheet(
                prefs: $prefs,
                translationEnabled: $translationEnabled,
                translationBusy: translationBusy,
                translationError: translationError,
                cacheStatus: isWebImport ? String(localized: "Web page · Available offline")
                    : (cached && !generating ? String(localized: "Cached · No tokens") : nil),
                onTranslationRetry: { startTranslation(force: true) },
                onReadPDF: openOriginalPDF,
                onRegenerate: isWebImport ? nil : { requestRegeneration() },
                shareTitle: String(localized: "Share HTML"),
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
        .confirmationDialog("Regenerate the reflowed version?", isPresented: $showRegen, titleVisibility: .visible) {
            Button("Regenerate (uses tokens)", role: .destructive) {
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
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes the current cache and calls \(AIService.provider.displayName) again. Reading a cached version uses no tokens.")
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
            job.error = String(localized: "No \(AIService.provider.displayName) API key yet. Add one in Settings and try again.")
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
                store.toast(String(localized: "Reflow finished and cached on this device"), kind: .success)
            }
        }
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
                store.toast(String(localized: "AI translation finished and cached on this device"), kind: .success)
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
            Text("AI is translating the reflowed version")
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
        ReaderBar(
            onBack: closeReader,
            onSettings: { showSettings = true },
            title: TitleCleanup.clean(doc?.title ?? "")
        )
    }

    private var readerLoading: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)
                .tint(Ink.gold)
            Text("Restoring the reading layout")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Ink.inkDim)
            Text("Formulas and figures load from the cache on this device")
                .font(.caption)
                .foregroundStyle(Ink.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Ink.bg0)
        .accessibilityLabel("Loading the reading view")
    }

    // MARK: - 生成进度 / 错误

    private var progressCard: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.large)
                .tint(Ink.gold)
            Text("AI reflow in progress")
                .font(Serif.font(17, weight: .semibold))
                .foregroundStyle(Ink.ink)
            if let start = generationStart {
                let secs = Int(context.date.timeIntervalSince(start))
                Text("Elapsed: \(secs / 60) min \(secs % 60) sec")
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
                stepRow(1, String(localized: "Extract PDF text"), done: job.phase != .extract, detail: job.chars > 0 ? String(localized: "\(job.chars) characters") : nil)
                stepRow(2, String(localized: "Reflow by section"), done: job.chunkTotal > 0 && job.chunkDone >= job.chunkTotal, detail: job.chunkTotal > 0 ? String(localized: "\(job.chunkDone) / \(job.chunkTotal) segments") : nil)
                stepRow(3, String(localized: "Assemble and render figures"), done: job.phase == .done, detail: nil)
            }
            .frame(maxWidth: 280, alignment: .leading)
            Text("Formulas rebuilt with KaTeX · Figures keep their original page numbers")
                .font(.caption)
                .foregroundStyle(Ink.muted)
            Button("Cancel") {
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
            Text("Reflow failed")
                .font(Serif.font(17, weight: .semibold))
                .foregroundStyle(Ink.ink)
            Text(job.error ?? String(localized: "Unknown error"))
                .font(.subheadline)
                .foregroundStyle(Ink.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
            HStack(spacing: 10) {
                Button("Retry") { startGeneration() }
                    .appProminentAction()
                if AIService.currentToken == nil {
                    Button("Set up API key") { showModelSettings = true }
                        .buttonStyle(CyanButtonStyle())
                }
                Button("Back", action: closeReader)
                    .buttonStyle(QuietButtonStyle())
            }
        }
        .padding(28)
        .glassSurface(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func exportShare() {
        guard let bodyHTML else { return }
        let html = ReaderContent.exportHTML(doc: doc, body: bodyHTML, prefs: prefs)
        let name = (doc?.title ?? "paper").replacingOccurrences(of: "[/\\\\:*?\"<>|]", with: "_", options: .regularExpression)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name + String(localized: "-AI-reflow.html"))
        try? html.write(to: url, atomically: true, encoding: .utf8)
        shareURL = url
    }
}

enum ReaderShellBridge {
    static func shell(doc: Doc?, body: String,
                      kicker: String = String(localized: "AI REFLOW · READING VERSION"), showAbstract: Bool = true) -> String {
        ReaderContent.shell(doc: doc, body: body, kicker: kicker, showAbstract: showAbstract)
    }
    @MainActor
    static func placeholder(doc: Doc?, paper: ReaderPaper, colorScheme: ColorScheme) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("AI REFLOW · READING VERSION")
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

