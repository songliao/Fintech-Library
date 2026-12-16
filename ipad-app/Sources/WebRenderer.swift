import SwiftUI
import WebKit

enum ReaderPaper: String, Codable, CaseIterable, Identifiable {
    /// rawValue 保持不变，兼容已保存的用户偏好。
    case warm, white, cool
    var id: String { rawValue }
    var label: String {
        switch self {
        case .warm: return String(localized: "Misty white")
        case .white: return String(localized: "Pure white")
        case .cool: return String(localized: "Cool gray")
        }
    }
    private func hex(_ scheme: ColorScheme) -> UInt32 {
        switch (self, scheme) {
        case (.warm, .dark): return 0x0f141e
        case (.warm, .light): return 0xf7f8fa
        case (.white, .dark): return 0x111827
        case (.white, .light): return 0xffffff
        case (.cool, .dark): return 0x0d1b1e
        case (.cool, .light): return 0xeef1f6
        @unknown default: return 0x0f141e
        }
    }
    func color(_ scheme: ColorScheme) -> Color { Color(hex: hex(scheme)) }
    /// 纸张色直接写进网页的 --page-bg，不再依赖 data-paper + 媒体查询。
    /// 这样「纸张颜色」在正文、导出 HTML 与对照翻译页都能即时生效。
    func cssHex(_ scheme: ColorScheme) -> String {
        let raw = String(hex(scheme), radix: 16)
        return "#" + String(repeating: "0", count: max(0, 6 - raw.count)) + raw
    }
}

/// 阅读正文字体。stack 是 CSS font-family 值，原样传给网页。
enum ReaderFont: String, Codable, CaseIterable, Identifiable {
    case system, songti, kaiti, yuanti
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: return String(localized: "System")
        case .songti: return String(localized: "Songti")
        case .kaiti: return String(localized: "Kaiti")
        case .yuanti: return String(localized: "Rounded")
        }
    }
    var stack: String {
        switch self {
        case .system: return "-apple-system, \"PingFang SC\", \"Helvetica Neue\", sans-serif"
        case .songti: return "\"Songti SC\", \"STSong\", \"Noto Serif SC\", serif"
        case .kaiti: return "\"Kaiti SC\", \"STKaiti\", \"KaiTi\", serif"
        case .yuanti: return "\"Yuanti SC\", \"STYuanti\", \"PingFang SC\", sans-serif"
        }
    }
}

struct ReaderPrefs: Codable, Equatable {
    var fs: Int = 1
    var wide = false
    var paper: ReaderPaper = .warm
    var font: ReaderFont = .system

    var fontSize: Double { [14.5, 16, 18.5][max(0, min(fs, 2))] }
    /// 辅助功能用的档位名；界面上只显示三个不同大小的字母 A，不出现「小 / 中 / 大」文字。
    static let fontSizeLabels = [String(localized: "Small A"), String(localized: "Medium A"), String(localized: "Large A")]

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fs = (try? c.decode(Int.self, forKey: .fs)) ?? 1
        wide = (try? c.decode(Bool.self, forKey: .wide)) ?? false
        paper = (try? c.decode(ReaderPaper.self, forKey: .paper)) ?? .warm
        font = (try? c.decode(ReaderFont.self, forKey: .font)) ?? .system
    }

    static func load(defaultWide: Bool = false) -> ReaderPrefs {
        guard let raw = UserDefaults.standard.data(forKey: "readerPrefs"),
              let p = try? JSONDecoder().decode(ReaderPrefs.self, from: raw) else {
            var prefs = ReaderPrefs()
            prefs.wide = defaultWide
            return prefs
        }
        return p
    }
    func save() {
        if let raw = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(raw, forKey: "readerPrefs")
        }
    }
}

/// 常驻标题栏：左侧返回、右侧页面设置，中间是文献标题；不随滚动隐藏。
struct ReaderBar: View {
    let onBack: () -> Void
    let onSettings: () -> Void
    var title = ""

    var body: some View {
        HStack(spacing: 12) {
            readerButton("chevron.left", label: String(localized: "Back"), action: onBack)
            Spacer(minLength: 8)
            if !title.isEmpty {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Ink.inkDim)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            readerButton("slider.horizontal.3", label: String(localized: "Page settings"), action: onSettings)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(.bar)
    }

    /// 44pt 只是命中区，视觉保持系统工具栏的小图标尺寸；
    /// 不再套 .glass 按钮样式，否则系统会在 44pt 外再加内边距与玻璃圆底。
    private func readerButton(_ systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.body.weight(.semibold))
                .foregroundStyle(Ink.ink)
                .frame(width: Design.minTap, height: Design.minTap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

struct ReaderSettingsSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("appTheme") private var themeRaw = ThemeMode.system.rawValue
    @Binding var prefs: ReaderPrefs
    @Binding var translationEnabled: Bool

    var translationBusy = false
    var translationError: String?
    var cacheStatus: String?
    var typographyNote: String?
    var onTranslationRetry: () -> Void = {}
    var onReadPDF: (() -> Void)? = nil
    var onOpenReflow: (() -> Void)? = nil
    var onRegenerate: (() -> Void)? = nil
    var shareTitle = String(localized: "Share")
    var onShare: () -> Void = {}
    var thumbnails: Binding<Bool>? = nil
    @State private var showAISettings = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 12) {
                    typographyGroup
                    paperGroup
                    translationGroup
                    if let thumbnails {
                        settingsGroup {
                            Toggle("Show thumbnails", isOn: thumbnails)
                                .tint(Ink.gold)
                        }
                    }
                    actionsGroup
                }
                .frame(maxWidth: 720, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .presentationContentInteraction(.scrolls)
            .accessibilityIdentifier("readerSettingsScroll")
        }
        .background(Ink.bg0)
        .onChange(of: prefs) { _, _ in prefs.save() }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $showAISettings) { SettingsView() }
    }

    private var typographyGroup: some View {
        settingsGroup {
            HStack {
                Text("Text size")
                    .foregroundStyle(Ink.inkDim)
                Spacer()
                fontSizeSegments
            }
            Divider()
            HStack {
                Text("Font")
                    .foregroundStyle(Ink.inkDim)
                Spacer()
                Picker("Font", selection: $prefs.font) {
                    ForEach(ReaderFont.allCases) { f in
                        Text(f.label).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 216)
                .tint(Ink.gold)
            }
            Divider()
            HStack {
                Text("Page width")
                    .foregroundStyle(Ink.inkDim)
                Spacer()
                Picker("Page width", selection: $prefs.wide) {
                    Text("Comfortable").tag(false)
                    Text("Wide").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 150)
                .tint(Ink.gold)
            }
            if let typographyNote {
                Text(typographyNote)
                    .font(.caption)
                    .foregroundStyle(Ink.faint)
                    .padding(.top, 8)
            }
        }
    }

    /// 三档字号沿用系统分段控件的外观，但每段只放一个字母 A，靠字形大小区分档位；
    /// 小 / 中 / 大 只作为辅助功能标签，不出现在界面上。
    private var fontSizeSegments: some View {
        HStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { index in
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { prefs.fs = index }
                } label: {
                    Text("A")
                        .font(.system(size: [13, 17, 23][index], weight: .medium))
                        .foregroundStyle(prefs.fs == index ? Ink.ink : Ink.muted)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .background {
                            if prefs.fs == index {
                                Capsule(style: .continuous)
                                    .fill(Ink.bg1)
                                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.32 : 0.10),
                                            radius: 2, y: 1)
                                    .padding(2)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(ReaderPrefs.fontSizeLabels[index])
                .accessibilityAddTraits(prefs.fs == index ? .isSelected : [])
            }
        }
        .frame(width: 168, height: 36)
        .background(Color(uiColor: .tertiarySystemFill), in: Capsule(style: .continuous))
    }

    private var paperGroup: some View {
        settingsGroup {
            HStack {
                Text("Paper color")
                    .foregroundStyle(Ink.inkDim)
                Spacer()
                HStack(spacing: 12) {
                    ForEach(ReaderPaper.allCases) { paper in
                        Button { prefs.paper = paper } label: {
                            VStack(spacing: 4) {
                                ZStack {
                                    Circle().fill(paper.color(colorScheme)).frame(width: 30, height: 30)
                                    Circle().strokeBorder(Ink.lineStrong, lineWidth: 1)
                                    if prefs.paper == paper {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(colorScheme == .light ? Ink.ink : .white)
                                    }
                                }
                                Text(paper.label)
                                    .font(.caption2)
                                    .foregroundStyle(Ink.muted)
                            }
                        }
                        .buttonStyle(.plain)
                        .frame(minWidth: Design.minTap, minHeight: Design.minTap)
                        .accessibilityLabel(paper.label)
                        .accessibilityAddTraits(prefs.paper == paper ? .isSelected : [])
                    }
                }
            }
            Divider()
            HStack {
                Text("Appearance")
                    .foregroundStyle(Ink.inkDim)
                Spacer()
                Picker("Appearance", selection: $themeRaw) {
                    ForEach(ThemeMode.allCases) { mode in Text(mode.label).tag(mode.rawValue) }
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
                .tint(Ink.gold)
            }
        }
    }

    private var translationGroup: some View {
        settingsGroup {
            Toggle("AI translation", isOn: $translationEnabled)
                .tint(Ink.gold)
            Text("AI translation, paragraph by paragraph: the Chinese translation appears under each original paragraph. In the original PDF, pages are translated and aligned paragraph by paragraph. Cached results use no tokens.")
                .font(.caption)
                .foregroundStyle(Ink.muted)
                .padding(.top, 6)
            if translationBusy {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("AI is translating. The result is cached automatically.")
                        .font(.caption)
                        .foregroundStyle(Ink.cyan)
                }
                .padding(.top, 8)
            }
            if let translationError {
                Text(translationError)
                    .font(.caption)
                    .foregroundStyle(Ink.amber)
                    .padding(.top, 8)
                HStack(spacing: 12) {
                    Button("Retry translation", action: onTranslationRetry)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Ink.cyan)
                        .frame(minHeight: Design.minTap)
                    Button("Set API key") { showAISettings = true }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Ink.cyan)
                        .frame(minHeight: Design.minTap)
                }
                .padding(.top, 6)
            }
            if let cacheStatus {
                Label(cacheStatus, systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(Ink.green)
                    .padding(.top, 8)
            }
        }
    }

    private var actionsGroup: some View {
        settingsGroup {
            if let onReadPDF {
                Button(action: onReadPDF) {
                    settingsAction(String(localized: "Read original PDF"), icon: "doc.richtext")
                }
            }
            if let onOpenReflow {
                Button(action: onOpenReflow) {
                    settingsAction(String(localized: "Open AI Reflow"), icon: "sparkles")
                }
            }
            if let onRegenerate {
                Button { showAISettings = false; onRegenerate() } label: {
                    settingsAction(String(localized: "Regenerate AI reflow"), icon: "arrow.clockwise")
                }
                .disabled(translationBusy)
            }
            Button { showAISettings = false; onShare() } label: {
                settingsAction(shareTitle, icon: "square.and.arrow.up")
            }
            Button { showAISettings = true } label: {
                settingsAction(String(localized: "AI model and API key"), icon: "key")
            }
        }
    }

    private func settingsAction(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Ink.inkDim)
            .frame(maxWidth: .infinity, minHeight: Design.minTap, alignment: .leading)
    }

    private func settingsGroup<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) { content() }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Ink.bg1, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

final class ReaderSchemeHandler: NSObject, WKURLSchemeHandler {
    let figsRoot: URL
    private var stopped = Set<ObjectIdentifier>()
    private let lock = NSLock()

    init(figsRoot: URL) { self.figsRoot = figsRoot }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        let key = ObjectIdentifier(urlSchemeTask)
        lock.lock(); stopped.remove(key); lock.unlock()
        guard let url = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(NSError(domain: "flib", code: 400)); return
        }
        let path = url.path
        var candidates: [URL] = []
        let bundle = Bundle.main.resourceURL ?? Bundle.main.bundleURL
        switch url.host {
        case "katex":
            candidates = [
                bundle.appendingPathComponent("Seed/katex" + path),
                bundle.appendingPathComponent("katex" + path),
                bundle.appendingPathComponent((path as NSString).lastPathComponent),
            ]
        case "web":
            let file = path.hasSuffix("math-repair.js") ? "MathRepair.js" : "ReaderBoot.js"
            candidates = [
                bundle.appendingPathComponent(file),
                bundle.appendingPathComponent("Seed/" + file),
            ]
        case "figs":
            let rel = path.hasPrefix("/") ? String(path.dropFirst()) : path
            candidates = [figsRoot.appendingPathComponent(rel)]
        default:
            candidates = []
        }
        var data: Data?
        var mime = "application/octet-stream"
        for c in candidates {
            if let d = try? Data(contentsOf: c) {
                data = d
                mime = Self.mime(for: c.pathExtension)
                break
            }
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.lock.lock(); let isStopped = self.stopped.contains(key); self.lock.unlock()
            guard !isStopped else { return }
            guard let data else {
                urlSchemeTask.didFailWithError(NSError(domain: "flib", code: 404))
                return
            }
            let resp = URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: "utf-8")
            urlSchemeTask.didReceive(resp)
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {
        lock.lock(); stopped.insert(ObjectIdentifier(urlSchemeTask)); lock.unlock()
    }

    static func mime(for ext: String) -> String {
        switch ext.lowercased() {
        case "css": return "text/css"
        case "js": return "text/javascript"
        case "woff2": return "font/woff2"
        case "woff": return "font/woff"
        case "ttf": return "font/ttf"
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "html": return "text/html"
        default: return "application/octet-stream"
        }
    }
}

struct ReaderWebView: UIViewRepresentable {
    let html: String
    let prefs: ReaderPrefs
    let figsRoot: URL
    var onOpenPDF: (String, Int) -> Void
    var colorScheme: ColorScheme?
    var initialOffset: Double?
    var onOffset: (Double) -> Void
    var onProgress: (Double) -> Void = { _ in }
    var onReady: () -> Void
    /// V3 读写页的段落收集桥（可选；现有全屏阅读器不传，行为不变）
    var capture: ReaderCaptureBridge? = nil

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let handler = ReaderSchemeHandler(figsRoot: figsRoot)
        config.setURLSchemeHandler(handler, forURLScheme: "flib")
        context.coordinator.handler = handler
        if let capture {
            config.userContentController.add(capture, name: "fl")
            config.userContentController.addUserScript(
                WKUserScript(source: capture.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        let web = WKWebView(frame: .zero, configuration: config)
        capture?.web = web
        web.navigationDelegate = context.coordinator
        web.scrollView.delegate = context.coordinator
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.scrollView.indicatorStyle = .default
        web.scrollView.contentInsetAdjustmentBehavior = .never
        // 正文只允许纵向滚动：禁止横向回弹与方向漂移，表格/公式的横向滚动交给内部容器
        web.scrollView.alwaysBounceHorizontal = false
        web.scrollView.showsHorizontalScrollIndicator = false
        web.scrollView.isDirectionalLockEnabled = true
        web.scrollView.clipsToBounds = true
        web.overrideUserInterfaceStyle = Self.style(colorScheme)
        web.allowsLinkPreview = false
        context.coordinator.web = web
        context.coordinator.load(html)
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        context.coordinator.parent = self
        web.overrideUserInterfaceStyle = Self.style(colorScheme)
        if context.coordinator.lastHTML != html {
            context.coordinator.load(html)
        } else {
            context.coordinator.applyPrefs()
        }
    }

    static func dismantleUIView(_ web: WKWebView, coordinator: Coordinator) {
        web.configuration.userContentController.removeScriptMessageHandler(forName: "fl")
        coordinator.reportProgress(force: true)
        web.scrollView.delegate = nil
        web.navigationDelegate = nil
    }

    private static func style(_ scheme: ColorScheme?) -> UIUserInterfaceStyle {
        switch scheme {
        case .some(.dark): return .dark
        case .some(.light): return .light
        case .none: return .unspecified
        @unknown default: return .unspecified
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, UIScrollViewDelegate {
        var parent: ReaderWebView
        weak var web: WKWebView?
        var handler: ReaderSchemeHandler?
        var lastHTML: String?
        private var prefsApplied = false
        private var lastProgressSave: TimeInterval = 0

        init(_ parent: ReaderWebView) { self.parent = parent }

        func load(_ html: String) {
            lastHTML = html
            prefsApplied = false
            web?.loadHTMLString(html, baseURL: URL(string: "flib://read/"))
        }

        func applyPrefs() {
            let p = parent.prefs
            let scheme = parent.colorScheme ?? .light
            // V3 读写页：白纸 = 系统背景，宋体 = New York + 宋体（§3.4）
            let v3 = parent.capture != nil
            let bg = v3 && p.paper == .white ? (scheme == .dark ? "#000000" : "#ffffff") : p.paper.cssHex(scheme)
            let font = Self.jsLiteral(v3 && p.font == .songti ? "ui-serif, \"New York\", \"Songti SC\", serif" : p.font.stack)
            web?.evaluateJavaScript(
                "window.flPrefs && flPrefs(\(p.fs), \(p.wide), \"\(p.paper.rawValue)\", \"\(bg)\", \(font))"
            )
        }

        /// 把 Swift 字符串编码成 JS 字符串字面量（含字体栈里的引号）。
        private static func jsLiteral(_ s: String) -> String {
            guard let data = try? JSONEncoder().encode(s),
                  let out = String(data: data, encoding: .utf8) else { return "\"\"" }
            return out
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !prefsApplied else { return }
            prefsApplied = true
            applyPrefs()
            if let offset = parent.initialOffset {
                webView.evaluateJavaScript("window.flRestore && flRestore(\(max(0, offset)))")
            }
            parent.onReady()
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            reportProgress(force: true)
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            // 主滚动视图永远停在 x=0，任何横向偏移都立即归零，页面不会左右漂移
            if scrollView.contentOffset.x != 0 {
                scrollView.contentOffset.x = 0
            }
            reportProgress()
        }

        func reportProgress(force: Bool = false) {
            guard let web else { return }
            let scroll = web.scrollView
            let maxOffset = scroll.contentSize.height - scroll.bounds.height
            guard maxOffset > 1 else { return }
            let value = max(0, Double(scroll.contentOffset.y))
            let now = Date().timeIntervalSinceReferenceDate
            guard force || now - lastProgressSave >= 0.25 else { return }
            lastProgressSave = now
            parent.onOffset(value)
            parent.onProgress(min(1, max(0, Double(scroll.contentOffset.y) / Double(maxOffset))))
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else { decisionHandler(.allow); return }
            if url.scheme == "flib", url.host == "pdf" {
                let id = url.path.hasPrefix("/") ? String(url.path.dropFirst()) : url.path
                let decoded = id.removingPercentEncoding ?? id
                var page = 1
                if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
                   let p = comps.queryItems?.first(where: { $0.name == "page" })?.value,
                   let n = Int(p) { page = n }
                DispatchQueue.main.async { self.parent.onOpenPDF(decoded, page) }
                decisionHandler(.cancel)
                return
            }
            if url.scheme == "flib" { decisionHandler(.allow); return }
            if navigationAction.navigationType == .linkActivated,
               let scheme = url.scheme, scheme == "http" || scheme == "https" {
                DispatchQueue.main.async { UIApplication.shared.open(url) }
                decisionHandler(.cancel)
                return
            }
            decisionHandler(navigationAction.navigationType == .other ? .allow : .cancel)
        }
    }
}

enum ReaderContent {
    /// 回填图版与「原文第 N 页」链接，与 web 端 applyFigures 行为一致。
    static func prepare(_ raw: String, meta: AICacheMeta?, id: String) -> String {
        // 网页存档是原网页正文，里面的代码示例不能被当成公式改写；只修 AI 重排的输出
        let html = meta?.model == "web-import" ? raw : MathRepair.repairHTML(raw)
        guard let re = try? NSRegularExpression(pattern: "<figure\\b[^>]*data-page=\"(\\d{1,4})\"[^>]*>") else { return html }
        let ns = html as NSString
        let matches = re.matches(in: html, range: NSRange(location: 0, length: ns.length))
        var out = html
        for m in matches.reversed() {
            guard let openRange = Range(m.range, in: out),
                  let pageRange = Range(m.range(at: 1), in: out),
                  let page = Int(out[pageRange]) else { continue }
            let openTag = String(out[openRange])
            guard let closeIdx = out[openRange.upperBound...].range(of: "</figure>") else { continue }
            let inner = out[openRange.upperBound..<closeIdx.lowerBound]
            var insert = ""
            if let refs = meta?.figs[String(page)], !refs.isEmpty, !inner.contains("<img") {
                let imgs = refs.map { ref in
                    let width = ref.w.map { " width=\"\($0)\"" } ?? ""
                    let height = ref.h.map { " height=\"\($0)\"" } ?? ""
                    return "<img src=\"flib://figs/\(enc(id))/\(enc(ref.name))\" alt=\"\(htmlEscape(String(localized: "Figure from original page \(page)")))\"\(width)\(height)>"
                }.joined()
                insert += "<div class=\"fig-imgs\">\(imgs)</div>"
            }
            var replacement = openTag + insert + inner
            if !inner.contains("fig-src") {
                replacement += "<a class=\"fig-src\" href=\"flib://pdf/\(enc(id))?page=\(page)\">\(htmlEscape(String(localized: "Original page \(page) ↗")))</a>"
            }
            replacement += "</figure>"
            out.replaceSubrange(openRange.lowerBound..<closeIdx.upperBound, with: replacement)
        }
        return out
    }

    static func enc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? s
    }

    struct TranslationBlock: Sendable {
        let id: Int
        let range: NSRange
        let html: String
        let text: String
    }

    static func translationBlocks(_ html: String) -> [TranslationBlock] {
        guard let re = try? NSRegularExpression(pattern: "<(h[1-4]|p|li|figcaption)\\b[^>]*>([\\s\\S]*?)</\\1>") else { return [] }
        let ns = html as NSString
        var accepted: [NSRange] = []
        var blocks: [TranslationBlock] = []
        for match in re.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            if accepted.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) { continue }
            let inner = ns.substring(with: match.range(at: 2))
            let text = plainText(inner)
            guard text.count >= 2 else { continue }
            accepted.append(match.range)
            blocks.append(TranslationBlock(id: blocks.count, range: match.range, html: ns.substring(with: match.range), text: text))
        }
        return blocks
    }

    static func applyingReflowTranslation(_ html: String, translation: AIService.ReflowTranslation) -> String {
        var lookup: [String: String] = [:]
        for segment in translation.segments {
            let key = normalizeTranslationText(segment.orig)
            if !key.isEmpty { lookup[key] = segment.trans }
        }
        guard !lookup.isEmpty else { return html }
        var out = html
        for block in translationBlocks(html).reversed() {
            guard let translated = lookup[normalizeTranslationText(block.text)] else { continue }
            let insertion = "<div class=\"ai-translation\"><span>\(htmlEscape(String(localized: "AI translation")))</span><div>\(htmlEscape(translated))</div></div>"
            if let range = Range(block.range, in: out) {
                out.insert(contentsOf: insertion, at: range.upperBound)
            }
        }
        return out
    }

    private static func normalizeTranslationText(_ text: String) -> String {
        plainText(text).lowercased()
    }

    private static func plainText(_ html: String) -> String {
        var text = html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "&nbsp;", with: " ")
        text = text.replacingOccurrences(of: "&amp;", with: "&")
        text = text.replacingOccurrences(of: "&lt;", with: "<")
        text = text.replacingOccurrences(of: "&gt;", with: ">")
        text = text.replacingOccurrences(of: "&quot;", with: "\"")
        text = text.replacingOccurrences(of: "&#39;", with: "'")
        if let re = try? NSRegularExpression(pattern: "&#(\\d+);") {
            let ns = text as NSString
            for match in re.matches(in: text, range: NSRange(location: 0, length: ns.length)).reversed() {
                guard let value = UInt32(ns.substring(with: match.range(at: 1))),
                      let scalar = Unicode.Scalar(value) else { continue }
                if let range = Range(match.range, in: text) {
                    text.replaceSubrange(range, with: String(scalar))
                }
            }
        }
        return text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func lead(_ doc: Doc?, kicker: String = String(localized: "AI REFLOW · READING VERSION"), showAbstract: Bool = true) -> String {
        let title = htmlEscape(TitleCleanup.clean(doc?.title ?? String(localized: "AI Reflow")))
        let authors = htmlEscape(doc?.authorLine ?? "")
        let venue = htmlEscape(doc?.venue ?? "")
        var s = "<header class=\"ai-lead\"><div class=\"ai-lead-kicker\">\(htmlEscape(kicker))</div><h1>\(title)</h1>"
        if !authors.isEmpty { s += "<div class=\"ai-lead-authors\">\(authors)</div>" }
        if !venue.isEmpty { s += "<div class=\"ai-lead-venue\">\(venue)</div>" }
        if showAbstract, let ab = doc?.abstract, !ab.isEmpty {
            s += "<div class=\"ai-lead-abstract\"><b>\(htmlEscape(String(localized: "Abstract")))</b>\(htmlEscape(ab))</div>"
        }
        s += "</header>"
        return s
    }

    static func shell(doc: Doc?, body: String, kicker: String = String(localized: "AI REFLOW · READING VERSION"), showAbstract: Bool = true) -> String {
        """
        <!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src flib:; style-src 'unsafe-inline' flib:; img-src flib: data:; font-src flib:; connect-src 'none'">
        <title>\(htmlEscape(TitleCleanup.clean(doc?.title ?? "AI 重排")))</title>
        <link rel="stylesheet" href="flib://katex/katex.min.css">
        <style>\(css)</style></head>
        <body><article id="paper">\(lead(doc, kicker: kicker, showAbstract: showAbstract))\(body)</article>
        <script src="flib://katex/katex.min.js"></script>
        <script src="flib://katex/auto-render.min.js"></script>
        <script src="flib://web/math-repair.js"></script>
        <script src="flib://web/boot.js"></script>
        </body></html>
        """
    }

    static let css = """
    :root{--fs:16px;--page-bg:#0f141e;--page-ink:#e9e4d8}
    *{box-sizing:border-box}
    html,body{margin:0;padding:0;width:100%;max-width:100%;overflow-x:hidden}
    body{background:var(--page-bg);color:var(--page-ink);font-family:var(--reader-font,Georgia,"Songti SC",serif);line-height:1.95;-webkit-text-size-adjust:100%}
    article{max-width:820px;margin:0 auto;padding:44px 26px 90px;font-size:var(--fs);overflow-wrap:break-word}
    img{max-width:100%;height:auto}
    ::-webkit-scrollbar{width:10px;height:10px}
    ::-webkit-scrollbar-track{background:transparent}
    ::-webkit-scrollbar-thumb{background:rgba(148,163,190,.28);border-radius:6px;border:2px solid var(--page-bg)}
    ::-webkit-scrollbar-thumb:hover{background:rgba(148,163,190,.45)}
    .ai-lead{margin-bottom:34px;padding-bottom:26px;border-bottom:1px solid rgba(148,163,190,.16)}
    .ai-lead-kicker{font-family:Menlo,Consolas,monospace;font-size:11px;letter-spacing:.22em;color:#6fb9c6;margin-bottom:12px}
    .ai-lead h1{font-size:1.7em;line-height:1.4;color:#e9e4d8;margin:0 0 10px;font-weight:700}
    .ai-lead-authors{font-size:.85em;color:#c6c2b6}
    .ai-lead-venue{font-size:.8em;color:#8b93a7;font-style:italic;margin-top:2px}
    .ai-lead-abstract{margin-top:16px;padding:14px 16px;border-left:3px solid #b98a2e;background:rgba(215,165,72,.08);border-radius:0 10px 10px 0;font-family:-apple-system,"PingFang SC",sans-serif;font-size:.82em;line-height:1.8;color:#c6c2b6}
    .ai-lead-abstract b{display:block;font-size:11px;letter-spacing:.18em;color:#d7a548;margin-bottom:6px}
    h1,h2,h3,h4{color:#e9e4d8;line-height:1.45;margin:1.6em 0 .7em;font-weight:700}
    h2{font-size:1.35em;padding-bottom:.35em;border-bottom:1px solid rgba(148,163,190,.16);position:relative}
    h2::after{content:"";position:absolute;left:0;bottom:-1px;width:64px;height:2px;background:linear-gradient(90deg,#d7a548,transparent)}
    h3{font-size:1.12em;color:#d7a548}
    h4{font-size:1em;color:#6fb9c6}
    p{margin:0 0 1em}
    ul,ol{margin:0 0 1em 1.4em;padding:0}
    li{margin-bottom:.35em}
    a{color:#7f9cd0;text-decoration:none}
    blockquote{margin:0 0 1em;padding:10px 16px;border-left:3px solid #9b87c9;background:rgba(155,135,201,.08);border-radius:0 10px 10px 0;color:#c6c2b6}
    pre{font-family:Menlo,Consolas,monospace;font-size:.86em;line-height:1.8;margin:0 0 1em;padding:12px 16px;border-radius:10px;background:rgba(111,185,198,.06);border:1px solid rgba(111,185,198,.3);color:#6fb9c6;overflow-x:auto;white-space:pre-wrap;word-break:break-word}
    code{font-family:Menlo,Consolas,monospace;font-size:.88em;color:#6fb9c6;background:rgba(111,185,198,.1);padding:1px 5px;border-radius:5px}
    pre code{background:none;padding:0}
    table{width:100%;border-collapse:collapse;margin:0 0 1.2em;font-family:-apple-system,"PingFang SC",sans-serif;font-size:.82em;line-height:1.6;display:block;overflow-x:auto}
    th,td{border:1px solid rgba(148,163,190,.28);padding:7px 10px;text-align:left;vertical-align:top}
    th{background:rgba(215,165,72,.12);color:#d7a548}
    tr:nth-child(even) td{background:rgba(148,163,190,.05)}
    hr{border:0;border-top:1px dashed rgba(148,163,190,.28);margin:2em 0}
    sup,sub{font-size:.7em}
    .katex{font-size:1.06em}
    .katex-display{margin:1.1em 0;max-width:100%;overflow-x:auto;overflow-y:hidden;padding:2px 0;-webkit-overflow-scrolling:touch}
    .katex .tag{border:1px solid rgba(215,165,72,.5);background:rgba(215,165,72,.08);padding:2px 9px;border-radius:999px;font-family:Menlo,Consolas,monospace;font-size:11px;color:#d7a548}
    .katex .tag:has(.vlist-t){border:0;background:none;padding:0}
    .katex .tag .vlist-t .mord.text{border:1px solid rgba(215,165,72,.5);background:rgba(215,165,72,.08);padding:1px 9px;border-radius:999px}
    .ai-figure{margin:1.4em 0;padding:14px 16px;border:1px solid rgba(111,185,198,.3);border-radius:12px;background:rgba(111,185,198,.06)}
    .fig-imgs{display:flex;flex-direction:column;gap:10px;margin-bottom:12px}
    .fig-imgs img{display:block;max-width:100%;height:auto;border-radius:8px;background:#fff;padding:6px;border:1px solid rgba(148,163,190,.25)}
    .ai-figure figcaption{font-family:-apple-system,"PingFang SC",sans-serif;font-weight:600;font-size:12.5px;color:#6fb9c6;margin-bottom:6px}
    .fig-desc{font-family:-apple-system,"PingFang SC",sans-serif;font-size:13px;line-height:1.8;color:#8b93a7;margin:0 0 8px}
    .fig-src{font-family:Menlo,Consolas,monospace;font-size:11.5px;color:#d7a548;border-bottom:1px dashed rgba(215,165,72,.5)}
    .ai-translation{margin:10px 0 20px;padding:12px 15px;border-left:3px solid #6fb9c6;border-radius:0 10px 10px 0;background:rgba(111,185,198,.07);font-family:-apple-system,"PingFang SC",sans-serif;font-size:.9em;line-height:1.85;color:#c6c2b6}
    .ai-translation>span{display:block;margin-bottom:5px;font-size:10px;font-weight:700;letter-spacing:.16em;color:#6fb9c6}
    @media (prefers-color-scheme: dark){
    body[data-paper="white"]{--page-bg:#111827}
    body[data-paper="cool"]{--page-bg:#0d1b1e}
    }
    @media (prefers-color-scheme: light){
    \(lightOverrides)
    }
    """

    static let lightOverrides = """
    :root{--page-bg:#f7f8fa;--page-ink:#1c2430}
    html{color-scheme:light}
    body{background:var(--page-bg);color:#1c2430}
    body[data-paper="white"]{--page-bg:#ffffff}
    body[data-paper="cool"]{--page-bg:#eef1f6}
    body ::-webkit-scrollbar-thumb{background:rgba(60,74,96,.28);border-color:var(--page-bg)}
    body .ai-lead{border-bottom-color:rgba(60,74,96,.16)}
    body .ai-lead-kicker{color:#2f5fd0}
    body .ai-lead h1,body h1,body h2,body h3,body h4{color:#1c2430}
    body .ai-lead-authors{color:#475569}
    body .ai-lead-venue{color:#6b7688}
    body .ai-lead-abstract{border-left-color:#2f5fd0;background:rgba(47,95,208,.07);color:#475569}
    body .ai-lead-abstract b{color:#2f5fd0}
    body h2{border-bottom-color:rgba(60,74,96,.16)}
    body h2::after{background:linear-gradient(90deg,#2f5fd0,transparent)}
    body h3{color:#2f5fd0}
    body h4{color:#0e7475}
    body a{color:#2f5fd0}
    body blockquote{border-left-color:#68539a;background:rgba(104,83,154,.07);color:#475569}
    body pre{background:rgba(47,95,208,.05);border-color:rgba(47,95,208,.25);color:#24469f}
    body code{color:#24469f;background:rgba(47,95,208,.08)}
    body th,body td{border-color:rgba(60,74,96,.22)}
    body th{background:rgba(47,95,208,.08);color:#24469f}
    body tr:nth-child(even) td{background:rgba(60,74,96,.04)}
    body hr{border-top-color:rgba(60,74,96,.22)}
    body .katex .tag{border-color:rgba(47,95,208,.45);background:rgba(47,95,208,.07);color:#24469f}
    body .katex .tag:has(.vlist-t){background:none}
    body .katex .tag .vlist-t .mord.text{border-color:rgba(47,95,208,.45);background:rgba(47,95,208,.07)}
    body .ai-figure{border-color:rgba(14,116,117,.28);background:rgba(47,95,208,.04)}
    body .fig-imgs img{border-color:rgba(60,74,96,.2)}
    body .ai-figure figcaption{color:#0e7475}
    body .fig-desc{color:#6b7688}
    body .fig-src{color:#24469f;border-bottom-color:rgba(47,95,208,.45)}
    body .ai-translation{border-left-color:#2f5fd0;background:rgba(47,95,208,.05);color:#475569}
    body .ai-translation>span{color:#2f5fd0}
    """

    /// 从 bundle 读本地 KaTeX 资源；导出的 HTML 不再依赖 CDN，离线也能渲染公式。
    private static func bundledAsset(_ relative: String) -> Data? {
        let bundle = Bundle.main.resourceURL ?? Bundle.main.bundleURL
        let name = (relative as NSString).lastPathComponent
        let candidates = [
            bundle.appendingPathComponent("Seed/katex/" + relative),
            bundle.appendingPathComponent("katex/" + relative),
            bundle.appendingPathComponent("Seed/katex/" + name),
            bundle.appendingPathComponent("katex/" + name),
            bundle.appendingPathComponent(name),
            bundle.appendingPathComponent("Seed/" + name),
        ]
        for c in candidates { if let d = try? Data(contentsOf: c) { return d } }
        return nil
    }

    /// 把 KaTeX CSS 的字体改成内联 data URL：数学符号在离线文件里也不会变方框。
    private static func inlineKatexFonts(_ css: String) -> String {
        guard let re = try? NSRegularExpression(
            pattern: "url\\((fonts/[^)]+\\.(?:woff2|woff|ttf))\\)", options: []) else { return css }
        var out = css
        let matches = re.matches(in: css, range: NSRange(css.startIndex..., in: css))
        for m in matches.reversed() {
            guard let full = Range(m.range, in: out),
                  let r = Range(m.range(at: 1), in: out) else { continue }
            let rel = String(out[r])
            // woff2 内联即可离线显示；woff / ttf 只是老浏览器回退，留 CDN 地址控制文件体积
            let replacement = (rel.hasSuffix(".woff2") ? bundledAsset(rel) : nil)
                .map { "url(data:font/woff2;base64,\($0.base64EncodedString()))" }
                ?? "url(https://cdn.jsdelivr.net/npm/katex@0.16.22/dist/\(rel))"
            out.replaceSubrange(full, with: replacement)
        }
        return out
    }

    private static func inlineScript(_ js: String) -> String {
        "<script>" + js.replacingOccurrences(of: "</script", with: "<\\/script", options: [.caseInsensitive]) + "</script>"
    }

    static func exportHTML(doc: Doc?, body: String, prefs: ReaderPrefs? = nil) -> String {
        let p = prefs ?? ReaderPrefs()
        let bg = p.paper.cssHex(.light)
        let base = """
        html,body{overflow-x:hidden;max-width:100%}
        :root{--fs:\(p.fontSize)px;--reader-font:\(p.font.stack)}
        body{margin:0;background:\(bg);color:#1c2430;font-family:var(--reader-font,Georgia,"Songti SC",serif);line-height:1.95}
        article{max-width:760px;margin:0 auto;padding:48px 26px 90px;font-size:var(--fs)}
        """
        let title = htmlEscape(TitleCleanup.clean(doc?.title ?? String(localized: "AI Reflow")))

        // 与阅读器共用同一套 boot.js：包含公式环境规范化、KaTeX 渲染与超宽方程组自适应。
        let katexCSS = bundledAsset("katex.min.css").flatMap { String(data: $0, encoding: .utf8) }
        let katexJS = bundledAsset("katex.min.js").flatMap { String(data: $0, encoding: .utf8) }
        let autoJS = bundledAsset("auto-render.min.js").flatMap { String(data: $0, encoding: .utf8) }
        let bootJS = bundledAsset("ReaderBoot.js").flatMap { String(data: $0, encoding: .utf8) }
        let mathJS = MathRepair.source ?? ""

        let head: String
        let tail: String
        if let katexCSS, let katexJS, let autoJS, let bootJS {
            head = "<style>\(inlineKatexFonts(katexCSS))</style>"
            tail = inlineScript(katexJS) + inlineScript(autoJS) + inlineScript(mathJS) + inlineScript(bootJS)
        } else {
            head = "<link rel=\"stylesheet\" href=\"https://cdn.jsdelivr.net/npm/katex@0.16.22/dist/katex.min.css\">"
            tail = """
            <script defer src="https://cdn.jsdelivr.net/npm/katex@0.16.22/dist/katex.min.js"></script>
            <script defer src="https://cdn.jsdelivr.net/npm/katex@0.16.22/dist/contrib/auto-render.min.js" onload="renderMathInElement(document.body,{delimiters:[{left:'\\\\[',right:'\\\\]',display:true},{left:'\\\\(',right:'\\\\)',display:false},{left:'$$',right:'$$',display:true}],throwOnError:false});"></script>
            """
        }
        return """
        <!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <title>\(title) · AI 重排阅读版</title>
        \(head)
        <style>\(css)\(base)\(lightOverrides)html,body{background:\(bg)}</style></head>
        <body><article id="paper">\(body)</article>
        \(tail)
        </body></html>
        """
    }
}