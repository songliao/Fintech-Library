import SwiftUI

struct AIReaderView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("appTheme") private var themeRaw = ThemeMode.system.rawValue
    let id: String
    var reformat = false

    /// iPhone 等窄屏：次要操作收进「更多」菜单
    private var compact: Bool { hSize == .compact }

    @State private var prefs = ReaderPrefs.load(defaultWide: UIDevice.current.userInterfaceIdiom == .pad)
    @State private var bodyHTML: String?
    @State private var webReady = false
    @State private var meta: AICacheMeta?
    @State private var cached = false
    @State private var job = AIJob()
    @State private var generating = false
    @State private var showSettings = false
    @State private var showRegen = false
    @State private var shareURL: URL?
    @State private var pdfTarget: PDFTarget?
    @State private var task: Task<Void, Never>?
    @State private var generationStart: Date?
    @State private var headHeight: CGFloat = 110
    @State private var chromeHidden = false
    @State private var lastChromeChange: Date = .distantPast

    private var doc: Doc? { store.data.docs[id] }
    private var progressKey: String? {
        guard let meta else { return nil }
        return "readerProgress.\(id).\(meta.v).\(Int(meta.createdAt))"
    }
    private var restoreOffset: Double? {
        guard let progressKey else { return nil }
        return UserDefaults.standard.object(forKey: progressKey) as? Double
    }
    private var shellHTML: String {
        ReaderShellBridge.shell(doc: doc, body: bodyHTML ?? "")
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 0) {
                head
                Divider().overlay(Ink.line).opacity(chromeHidden ? 0 : 1)
                ZStack {
                    if bodyHTML != nil {
                        ReaderWebView(
                            html: shellHTML,
                            prefs: prefs,
                            figsRoot: store.figsDir,
                            onOpenPDF: { pid, page in pdfTarget = PDFTarget(id: pid, page: page) },
                            colorScheme: colorScheme,
                            initialOffset: restoreOffset,
                            onOffset: saveOffset,
                            onScrollDirection: handleScrollDirection,
                            onReady: { webReady = true }
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .ignoresSafeArea(edges: chromeHidden ? [.top, .bottom] : [.bottom])
                        .onChange(of: shellHTML) { _, _ in webReady = false }
                    } else {
                        ReaderShellBridge.placeholder(doc: doc)
                    }
                    if bodyHTML != nil && !webReady { readerLoading }
                    if generating { progressCard }
                    if job.phase == .failed { errorCard }
                }
            }
            if chromeHidden { floatPill }
        }
        .background(Ink.bg0)
        .onAppear(perform: open)
        .onDisappear { task?.cancel() }
        .onKeyPress(.init("h")) {
            setChromeHidden(!chromeHidden)
            return .handled
        }
        .fullScreenCover(item: $pdfTarget) { t in PDFReaderView(target: t) }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: Binding(
            get: { shareURL != nil },
            set: { if !$0 { shareURL = nil } }
        )) {
            if let url = shareURL { ShareSheet(items: [url]) }
        }
        .confirmationDialog("重新生成重排版？", isPresented: $showRegen, titleVisibility: .visible) {
            Button("重新生成（消耗 token）", role: .destructive) {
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
        if reformat {
            startGeneration()
            return
        }
        meta = store.aiMeta[id]
        if let raw = store.cachedHTML(id) {
            bodyHTML = ReaderContent.prepare(raw, meta: meta, id: id)
            cached = true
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

    private func setPrefs(_ mutate: (inout ReaderPrefs) -> Void) {
        mutate(&prefs)
        prefs.save()
    }

    // MARK: - 顶栏

    private var head: some View {
        VStack(spacing: 8) {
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
                .accessibilityLabel("关闭阅读页")
                VStack(alignment: .leading, spacing: 2) {
                    Text(doc?.title ?? id)
                        .font(Serif.font(15, weight: .semibold))
                        .foregroundStyle(Ink.ink)
                        .lineLimit(1)
                    badges
                }
                Spacer()
                if compact {
                    Button {
                        pdfTarget = PDFTarget(id: id)
                    } label: {
                        Label("PDF 原文", systemImage: "doc.richtext")
                    }
                    .buttonStyle(QuietButtonStyle())
                    Menu {
                        Button { showRegen = true } label: {
                            Label("重新生成（消耗 token）", systemImage: "arrow.clockwise")
                        }
                        .disabled(generating)
                        Button { exportShare() } label: {
                            Label("分享 HTML", systemImage: "square.and.arrow.up")
                        }
                        .disabled(bodyHTML == nil || generating)
                        Button { setChromeHidden(true) } label: {
                            Label("收起顶栏，全屏阅读", systemImage: "chevron.up")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 18))
                            .foregroundStyle(Ink.inkDim)
                            .frame(width: 32, height: 32)
                    }
                    .accessibilityLabel("更多阅读操作")
                } else {
                    Button {
                        pdfTarget = PDFTarget(id: id)
                    } label: {
                        Label("PDF 原文", systemImage: "doc.richtext")
                    }
                    .buttonStyle(QuietButtonStyle())
                    Button {
                        showRegen = true
                    } label: {
                        Label("重新生成", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(QuietButtonStyle())
                    .disabled(generating)
                    Button {
                        exportShare()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .buttonStyle(QuietButtonStyle())
                    .disabled(bodyHTML == nil || generating)
                    .accessibilityLabel("分享 HTML")
                    Button {
                        setChromeHidden(true)
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .buttonStyle(QuietButtonStyle())
                    .accessibilityLabel("收起顶栏，全屏阅读")
                }
            }
            HStack(spacing: 8) {
                toolButton("textformat.size.smaller", label: "缩小字号") {
                    setPrefs { $0.fs = max(0, $0.fs - 1) }
                }
                .disabled(prefs.fs == 0)
                toolButton("textformat.size.larger", label: "放大字号") {
                    setPrefs { $0.fs = min(2, $0.fs + 1) }
                }
                .disabled(prefs.fs == 2)
                toolToggle("宽栏", on: prefs.wide) { setPrefs { $0.wide.toggle() } }
                themeToggle
                Spacer()
                if !compact {
                    Text("快捷键 H 收起 / 展开顶栏")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Ink.faint)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Ink.bg1)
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

    private var themeToggle: some View {
        Button {
            themeRaw = colorScheme == .dark ? ThemeMode.light.rawValue : ThemeMode.dark.rawValue
        } label: {
            Label(colorScheme == .dark ? "浅色" : "深色",
                  systemImage: colorScheme == .dark ? "sun.max" : "moon")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Ink.inkDim)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(Ink.bg3, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Ink.line, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(colorScheme == .dark ? "切换到浅色" : "切换到深色")
        .accessibilityIdentifier("readerThemeToggle")
    }

    private var badges: some View {
        HStack(spacing: 6) {
            if !compact {
                badge(meta?.model ?? AIService.model, color: Ink.muted)
            }
            if let meta {
                if !compact {
                    badge("\(meta.chunks) 段", color: Ink.muted)
                    badge(fmtDate(meta.createdDate), color: Ink.muted)
                }
                badge(meta.v >= 2 ? "KaTeX 公式" : "旧版排版", color: meta.v >= 2 ? Ink.cyan : Ink.amber)
                if meta.truncated { badge("正文过长已截断", color: Ink.amber) }
            }
            if cached && !generating { badge("已缓存 · 零 token", color: Ink.green) }
            if generating { badge("重排中", color: Ink.gold) }
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(color.opacity(0.1), in: Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(0.3), lineWidth: 1))
    }

    private func toolButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(Ink.inkDim)
                .frame(width: 34, height: 28)
                .background(Ink.bg3, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Ink.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func toolToggle(_ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 12, weight: on ? .semibold : .medium))
                .foregroundStyle(on ? Ink.gold : Ink.inkDim)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(on ? Ink.goldSoft : Ink.bg3, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(on ? Ink.gold.opacity(0.45) : Ink.line, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(on ? "已开启" : "已关闭")
    }

    private var floatPill: some View {
        HStack(spacing: 0) {
            Button {
                setChromeHidden(false)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                    Text("顶栏")
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .foregroundStyle(Ink.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("展开顶栏")
            Rectangle().fill(Ink.lineStrong).frame(width: 1, height: 18)
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Ink.inkDim)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 9)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭阅读页")
        }
        .background(Ink.bg1.opacity(0.88), in: Capsule())
        .overlay(Capsule().strokeBorder(Ink.cyan.opacity(0.35), lineWidth: 1))
        .shadow(color: Ink.shadow, radius: 16, y: 6)
        .padding(.top, 12)
        .padding(.trailing, 16)
        .transition(.move(edge: .top).combined(with: .opacity))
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
                    .font(.system(size: 11.5).monospacedDigit())
                    .foregroundStyle(Ink.muted)
            }
            if let detail = job.detail {
                Text(detail)
                    .font(.system(size: 12).monospaced())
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
                .font(.system(size: 11.5))
                .foregroundStyle(Ink.muted)
            Button("取消") {
                task?.cancel()
                generating = false
                job.phase = .idle
                dismiss()
            }
            .buttonStyle(QuietButtonStyle())
        }
        }
        .padding(28)
        .background(Ink.bg2.opacity(0.97), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Ink.lineStrong, lineWidth: 1))
        .shadow(color: Ink.shadow, radius: 30, y: 12)
    }

    private func stepRow(_ n: Int, _ title: String, done: Bool, detail: String?) -> some View {
        HStack(spacing: 9) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 14))
                .foregroundStyle(done ? Ink.green : Ink.faint)
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(done ? Ink.inkDim : Ink.ink)
            Spacer()
            if let detail {
                Text(detail)
                    .font(.system(size: 11.5).monospacedDigit())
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
                .font(.system(size: 13))
                .foregroundStyle(Ink.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
            HStack(spacing: 10) {
                Button("重试") { startGeneration() }
                    .buttonStyle(GoldButtonStyle())
                if AIService.currentToken == nil {
                    Button("去设置 API Key") { showSettings = true }
                        .buttonStyle(CyanButtonStyle())
                }
                Button("关闭") { dismiss() }
                    .buttonStyle(QuietButtonStyle())
            }
        }
        .padding(28)
        .background(Ink.bg2.opacity(0.97), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Ink.lineStrong, lineWidth: 1))
        .shadow(color: Ink.shadow, radius: 30, y: 12)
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
    static func placeholder(doc: Doc?) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("AI REFLOW · 重排阅读版")
                    .font(.system(size: 11, weight: .semibold).monospaced())
                    .tracking(2)
                    .foregroundStyle(Ink.cyan)
                Text(doc?.title ?? "")
                    .font(Serif.font(26, weight: .bold))
                    .foregroundStyle(Ink.ink)
                if let authors = doc?.authorLine, !authors.isEmpty {
                    Text(authors)
                        .font(.system(size: 13.5))
                        .foregroundStyle(Ink.inkDim)
                }
            }
            .frame(maxWidth: UIDevice.current.userInterfaceIdiom == .pad ? 1080 : 760, alignment: .leading)
            .padding(.horizontal, UIDevice.current.userInterfaceIdiom == .pad ? 40 : 22)
            .padding(.top, 44)
        }
    }
}

struct HeadHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 110
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}