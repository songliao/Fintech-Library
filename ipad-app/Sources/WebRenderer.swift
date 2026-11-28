import SwiftUI
import WebKit

struct ReaderPrefs: Codable, Equatable {
    var fs: Int = 1
    var wide = false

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
            candidates = [
                bundle.appendingPathComponent("ReaderBoot.js"),
                bundle.appendingPathComponent("Seed/ReaderBoot.js"),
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
    var onScrollDirection: (Bool) -> Void
    var onReady: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let handler = ReaderSchemeHandler(figsRoot: figsRoot)
        config.setURLSchemeHandler(handler, forURLScheme: "flib")
        context.coordinator.handler = handler
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        web.scrollView.delegate = context.coordinator
        web.scrollView.panGestureRecognizer.addTarget(
            context.coordinator,
            action: #selector(Coordinator.handlePan(_:))
        )
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.scrollView.indicatorStyle = .default
        web.scrollView.contentInsetAdjustmentBehavior = .never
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
        coordinator.reportProgress(force: true)
        web.scrollView.panGestureRecognizer.removeTarget(
            coordinator,
            action: #selector(Coordinator.handlePan(_:))
        )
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
        private var lastPanTranslation: CGFloat = 0
        private var lastProgressSave: TimeInterval = 0

        init(_ parent: ReaderWebView) { self.parent = parent }

        func load(_ html: String) {
            lastHTML = html
            prefsApplied = false
            web?.loadHTMLString(html, baseURL: URL(string: "flib://read/"))
        }

        func applyPrefs() {
            let p = parent.prefs
            web?.evaluateJavaScript("window.flPrefs && flPrefs(\(p.fs), \(p.wide))")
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

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            switch gesture.state {
            case .began:
                lastPanTranslation = gesture.translation(in: gesture.view).y
            case .changed:
                let translation = gesture.translation(in: gesture.view).y
                let delta = translation - lastPanTranslation
                if abs(delta) > 3 {
                    parent.onScrollDirection(delta < 0)
                    lastPanTranslation = translation
                }
            case .ended, .cancelled, .failed:
                lastPanTranslation = 0
            default:
                break
            }
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            reportProgress(force: true)
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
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
    static func prepare(_ html: String, meta: AICacheMeta?, id: String) -> String {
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
                    "<img src=\"flib://figs/\(enc(id))/\(enc(ref.name))\" alt=\"原文第 \(page) 页图版\" width=\"\(ref.w)\" height=\"\(ref.h)\">"
                }.joined()
                insert += "<div class=\"fig-imgs\">\(imgs)</div>"
            }
            var replacement = openTag + insert + inner
            if !inner.contains("fig-src") {
                replacement += "<a class=\"fig-src\" href=\"flib://pdf/\(enc(id))?page=\(page)\">原文第 \(page) 页 ↗</a>"
            }
            replacement += "</figure>"
            out.replaceSubrange(openRange.lowerBound..<closeIdx.upperBound, with: replacement)
        }
        return out
    }

    static func enc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? s
    }

    static func lead(_ doc: Doc?) -> String {
        let title = htmlEscape(doc?.title ?? "AI 重排")
        let authors = htmlEscape(doc?.authorLine ?? "")
        let venue = htmlEscape(doc?.venue ?? "")
        var s = "<header class=\"ai-lead\"><div class=\"ai-lead-kicker\">AI REFLOW · 重排阅读版</div><h1>\(title)</h1>"
        if !authors.isEmpty { s += "<div class=\"ai-lead-authors\">\(authors)</div>" }
        if !venue.isEmpty { s += "<div class=\"ai-lead-venue\">\(venue)</div>" }
        if let ab = doc?.abstract, !ab.isEmpty {
            s += "<div class=\"ai-lead-abstract\"><b>摘要</b>\(htmlEscape(ab))</div>"
        }
        s += "</header>"
        return s
    }

    static func shell(doc: Doc?, body: String) -> String {
        """
        <!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src flib:; style-src 'unsafe-inline' flib:; img-src flib: data:; font-src flib:; connect-src 'none'">
        <title>\(htmlEscape(doc?.title ?? "AI 重排"))</title>
        <link rel="stylesheet" href="flib://katex/katex.min.css">
        <style>\(css)</style></head>
        <body><article id="paper">\(lead(doc))\(body)</article>
        <script src="flib://katex/katex.min.js"></script>
        <script src="flib://katex/auto-render.min.js"></script>
        <script src="flib://web/boot.js"></script>
        </body></html>
        """
    }

    static let css = """
    :root{--fs:16px}
    *{box-sizing:border-box}
    html,body{margin:0;padding:0}
    body{background:#0f141e;color:#e9e4d8;font-family:Georgia,"Songti SC","Noto Serif SC",serif;line-height:1.95;-webkit-text-size-adjust:100%}
    article{max-width:760px;margin:0 auto;padding:44px 26px 90px;font-size:var(--fs)}
    ::-webkit-scrollbar{width:10px;height:10px}
    ::-webkit-scrollbar-track{background:transparent}
    ::-webkit-scrollbar-thumb{background:rgba(148,163,190,.28);border-radius:6px;border:2px solid #0f141e}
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
    .katex-display{margin:1.1em 0;overflow-x:auto;overflow-y:hidden;padding:2px 0}
    .katex .tag{border:1px solid rgba(215,165,72,.5);background:rgba(215,165,72,.08);padding:2px 9px;border-radius:999px;font-family:Menlo,Consolas,monospace;font-size:11px;color:#d7a548}
    .ai-figure{margin:1.4em 0;padding:14px 16px;border:1px solid rgba(111,185,198,.3);border-radius:12px;background:rgba(111,185,198,.06)}
    .fig-imgs{display:flex;flex-direction:column;gap:10px;margin-bottom:12px}
    .fig-imgs img{display:block;max-width:100%;height:auto;border-radius:8px;background:#fff;padding:6px;border:1px solid rgba(148,163,190,.25)}
    .ai-figure figcaption{font-family:-apple-system,"PingFang SC",sans-serif;font-weight:600;font-size:12.5px;color:#6fb9c6;margin-bottom:6px}
    .fig-desc{font-family:-apple-system,"PingFang SC",sans-serif;font-size:13px;line-height:1.8;color:#8b93a7;margin:0 0 8px}
    .fig-src{font-family:Menlo,Consolas,monospace;font-size:11.5px;color:#d7a548;border-bottom:1px dashed rgba(215,165,72,.5)}
    @media (prefers-color-scheme: light){
    \(lightOverrides)
    }
    """

    static let lightOverrides = """
    html{color-scheme:light}
    body{background:#f3eee4;color:#202b33}
    body ::-webkit-scrollbar-thumb{background:rgba(108,116,111,.3);border-color:#f3eee4}
    body .ai-lead{border-bottom-color:rgba(117,102,78,.2)}
    body .ai-lead-kicker{color:#0e7475}
    body .ai-lead h1,body h1,body h2,body h3,body h4{color:#202b33}
    body .ai-lead-authors{color:#47535a}
    body .ai-lead-venue{color:#6c746f}
    body .ai-lead-abstract{border-left-color:#956512;background:rgba(149,101,18,.08);color:#47535a}
    body .ai-lead-abstract b{color:#956512}
    body h2{border-bottom-color:rgba(117,102,78,.2)}
    body h2::after{background:linear-gradient(90deg,#956512,transparent)}
    body h3{color:#956512}
    body h4{color:#0e7475}
    body a{color:#3d5f9c}
    body blockquote{border-left-color:#68539a;background:rgba(104,83,154,.07);color:#47535a}
    body pre{background:rgba(14,116,117,.05);border-color:rgba(14,116,117,.28);color:#0e7475}
    body code{color:#0e7475;background:rgba(14,116,117,.08)}
    body th,body td{border-color:rgba(117,102,78,.28)}
    body th{background:rgba(149,101,18,.1);color:#956512}
    body tr:nth-child(even) td{background:rgba(117,102,78,.04)}
    body hr{border-top-color:rgba(117,102,78,.28)}
    body .katex .tag{border-color:rgba(149,101,18,.5);background:rgba(149,101,18,.08);color:#956512}
    body .ai-figure{border-color:rgba(14,116,117,.28);background:rgba(14,116,117,.05)}
    body .fig-imgs img{border-color:rgba(117,102,78,.25)}
    body .ai-figure figcaption{color:#0e7475}
    body .fig-desc{color:#6c746f}
    body .fig-src{color:#956512;border-bottom-color:rgba(149,101,18,.5)}
    """

    static func exportHTML(doc: Doc?, body: String) -> String {
        let base = """
        body{margin:0;background:#f3eee4;color:#202b33;font-family:Georgia,"Songti SC",serif;line-height:1.95}
        article{max-width:760px;margin:0 auto;padding:48px 26px 90px;font-size:16px}
        """
        return """
        <!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <title>\(htmlEscape(doc?.title ?? "AI 重排")) · AI 重排阅读版</title>
        <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/katex@0.16.22/dist/katex.min.css">
        <style>\(css)\(base)\(lightOverrides)</style></head>
        <body><article>\(body)</article>
        <script defer src="https://cdn.jsdelivr.net/npm/katex@0.16.22/dist/katex.min.js"></script>
        <script defer src="https://cdn.jsdelivr.net/npm/katex@0.16.22/dist/contrib/auto-render.min.js" onload="renderMathInElement(document.body,{delimiters:[{left:'\\\\[',right:'\\\\]',display:true},{left:'\\\\(',right:'\\\\)',display:false},{left:'$$',right:'$$',display:true}],throwOnError:false});"></script>
        </body></html>
        """
    }
}