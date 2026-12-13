import Foundation
import UIKit

/// 从网页 / 微信公众号文章链接抓取并解析出的文献内容
struct WebArticle {
    var url: String
    var title: String
    var author: String
    var site: String
    var publishedDate: String
    /// 清洗后的正文 HTML（图片此时仍是绝对远程 URL）
    var bodyHTML: String
    var plainText: String
    var isWeChat: Bool

    var year: Int? { Int(String(publishedDate.prefix(4))) }
}

enum WebImportError: LocalizedError {
    case badURL
    case network
    case http(Int)
    case emptyContent
    case pdf

    var errorDescription: String? {
        switch self {
        case .badURL: return String(localized: "Enter a valid http(s) web link.")
        case .network: return String(localized: "The request failed. Check your connection and whether the link opens.")
        case .http(let code): return String(localized: "Couldn't fetch the page (HTTP \(code)).")
        case .emptyContent: return String(localized: "No article text was found. The WeChat article may need to be opened in WeChat first, or the page may require signing in.")
        case .pdf: return String(localized: "Couldn't create the PDF archive. Please try again.")
        }
    }
}

enum WebImporter {
    private static let safariUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
    private static let wechatUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 MicroMessenger/8.0.40(0x1800282a) NetType/WIFI Language/zh_CN"
    private static let wechatReferer = "https://mp.weixin.qq.com/"

    // MARK: - 抓取

    static func fetch(_ input: String) async throws -> WebArticle {
        let url = try normalizedURL(input)
        #if DEBUG
        // UI 测试钩子：用本地 HTML 替代网络请求，仍按真实链接解析与归档
        if let path = ProcessInfo.processInfo.environment["FLIB_WEB_IMPORT_FIXTURE"], !path.isEmpty,
           let raw = try? Data(contentsOf: URL(fileURLWithPath: path)) {
            let html = decode(raw, contentType: "text/html; charset=utf-8",
                              probe: String(decoding: raw.prefix(2048), as: UTF8.self))
            return try parse(html: html, url: url)
        }
        #endif
        let html: String
        if url.isFileURL {
            // 本地 HTML：供 UI 测试注入 fixture，也支持把离线网页存进书库
            guard let raw = try? Data(contentsOf: url) else { throw WebImportError.network }
            html = decode(raw, contentType: "text/html; charset=utf-8", probe: String(decoding: raw.prefix(2048), as: UTF8.self))
        } else {
            var req = URLRequest(url: url)
            req.setValue(url.host?.contains("mp.weixin.qq.com") == true ? wechatUA : safariUA,
                         forHTTPHeaderField: "User-Agent")
            req.setValue(wechatReferer, forHTTPHeaderField: "Referer")
            req.setValue("zh-CN,zh;q=0.9,en;q=0.6", forHTTPHeaderField: "Accept-Language")
            req.timeoutInterval = 25
            let (data, response): (Data, URLResponse)
            do { (data, response) = try await URLSession.shared.data(for: req) }
            catch { throw WebImportError.network }
            let http = response as? HTTPURLResponse
            if let code = http?.statusCode, !(200...299).contains(code) { throw WebImportError.http(code) }
            html = decode(data, contentType: http?.value(forHTTPHeaderField: "Content-Type"),
                          probe: String(decoding: data.prefix(2048), as: UTF8.self))
        }
        return try parse(html: html, url: url)
    }

    /// 兼容用户直接粘贴整段分享文案、无 scheme 链接、微信带 #rd 的链接
    static func normalizedURL(_ input: String) throws -> URL {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { throw WebImportError.badURL }
        if !s.lowercased().hasPrefix("http") && !s.lowercased().hasPrefix("file") {
            s = firstCapture(s, pattern: "https?://[^\\s<>\"'）)，。；！？、]+") ?? s
        }
        if !s.contains("://") { s = "https://" + s }
        guard var comps = URLComponents(string: s),
              let scheme = comps.scheme?.lowercased(),
              ["http", "https", "file"].contains(scheme),
              comps.host != nil || scheme == "file",
              let url = comps.url else { throw WebImportError.badURL }
        // App Transport Security：http 链接优先升级为 https
        if scheme == "http" {
            comps.scheme = "https"
            comps.fragment = nil
            return comps.url ?? url
        }
        comps.fragment = nil
        return comps.url ?? url
    }

    private static func decode(_ data: Data, contentType: String?, probe: String) -> String {
        var enc = String.Encoding.utf8
        let declared = (contentType ?? "").lowercased()
        let charset = firstCapture(probe, pattern: "(?i)charset\\s*=\\s*[\"']?([\\w-]+)") ?? declared
        if charset.contains("gbk") || charset.contains("gb2312") || charset.contains("gb18030") {
            let cf = CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            enc = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
        } else if charset.contains("big5") {
            let cf = CFStringEncoding(CFStringEncodings.big5.rawValue)
            enc = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
        }
        return String(data: data, encoding: enc) ?? String(decoding: data, as: UTF8.self)
    }

    // MARK: - 解析

    static func parse(html: String, url: URL) throws -> WebArticle {
        // 微信文章可能经短链 / 转载页进入，用正文结构兜底识别
        let isWeChat = url.host?.contains("mp.weixin.qq.com") == true || html.contains("js_content")
        let title = extractTitle(html, isWeChat: isWeChat, url: url)
        let author = extractAuthor(html, isWeChat: isWeChat)
        let site = extractSite(html, isWeChat: isWeChat, author: author, url: url)
        let date = extractDate(html)

        let fragment: String?
        if isWeChat {
            fragment = balancedInner(html, tag: "div") { $0.lowercased().contains("js_content") }
                ?? balancedInner(html, tag: "div") { $0.lowercased().contains("rich_media_content") }
        } else {
            fragment = nil
        }
        var body = fragment
        if body == nil {
            for tag in ["article", "main"] {
                if let b = balancedInner(html, tag: tag, where: { _ in true }) { body = b; break }
            }
        }
        if body == nil {
            for key in ["article-content", "post-content", "entry-content", "markdown-body", "content", "article_content"] {
                if let b = balancedInner(html, tag: "div", where: { $0.lowercased().contains(key) }) { body = b; break }
            }
        }
        if body == nil { body = balancedInner(html, tag: "body", where: { _ in true }) }
        guard let rawBody = body else { throw WebImportError.emptyContent }

        let cleaned = cleanHTML(rawBody, baseURL: url)
        let text = plainText(from: cleaned)
        guard text.count >= 40 else { throw WebImportError.emptyContent }
        return WebArticle(url: url.absoluteString, title: title, author: author, site: site,
                          publishedDate: date, bodyHTML: cleaned, plainText: text,
                          isWeChat: isWeChat)
    }

    private static func extractTitle(_ html: String, isWeChat: Bool, url: URL) -> String {
        var raw: String?
        if isWeChat {
            raw = firstCapture(html, pattern: "(?is)<h1[^>]*id=[\"']activity-name[\"'][^>]*>([\\s\\S]*?)</h1>")
                ?? firstCapture(html, pattern: "var\\s+msg_title\\s*=\\s*['\"]([^'\"]+)['\"]")
        }
        raw = raw ?? meta(html, key: "og:title")
            ?? firstCapture(html, pattern: "(?is)<title[^>]*>([\\s\\S]*?)</title>")
        let cleaned = TitleCleanup.clean(plainText(from: raw ?? ""))
        return cleaned.isEmpty ? (url.host ?? String(localized: "Web document")) : cleaned
    }

    private static func extractAuthor(_ html: String, isWeChat: Bool) -> String {
        if isWeChat {
            if let a = firstCapture(html, pattern: "var\\s+nickname\\s*=\\s*['\"]([^'\"]+)['\"]") { return a }
            if let a = firstCapture(html, pattern: "(?is)<a[^>]*id=[\"']js_name[\"'][^>]*>([\\s\\S]*?)</a>") {
                return plainText(from: a)
            }
        }
        return meta(html, key: "author") ?? meta(html, key: "og:article:author") ?? ""
    }

    private static func extractSite(_ html: String, isWeChat: Bool, author: String, url: URL) -> String {
        if isWeChat { return String(localized: "WeChat Official Account") }
        return meta(html, key: "og:site_name") ?? url.host ?? String(localized: "Web page")
    }

    private static func extractDate(_ html: String) -> String {
        if let d = meta(html, key: "article:published_time") ?? meta(html, key: "publish_date") {
            return String(d.prefix(10))
        }
        if let ts = firstCapture(html, pattern: "var\\s+ct\\s*=\\s*[\"'](\\d{10})[\"']"), let t = Double(ts) {
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "zh_CN")
            return f.string(from: Date(timeIntervalSince1970: t))
        }
        if let d = firstCapture(html, pattern: "(?is)<time[^>]*datetime\\s*=\\s*[\"']([^\"']+)[\"']") {
            return String(d.prefix(10))
        }
        if let d = firstCapture(html, pattern: "((?:19|20)\\d{2}[-/年]\\d{1,2}[-/月]\\d{1,2})") {
            return d.replacingOccurrences(of: "年", with: "-").replacingOccurrences(of: "月", with: "-")
                .replacingOccurrences(of: "/", with: "-")
        }
        return ""
    }

    private static func meta(_ html: String, key: String) -> String? {
        for t in tokens(in: html) where t.name == "meta" {
            let k = (attr("property", in: t.attrs) ?? attr("name", in: t.attrs) ?? "").lowercased()
            if k == key.lowercased(), let v = attr("content", in: t.attrs), !v.isEmpty { return v }
        }
        return nil
    }

    // MARK: - HTML 清洗

    private struct TagToken {
        let range: NSRange
        let closing: Bool
        let name: String
        let attrs: String
    }

    private static func tokens(in html: String) -> [TagToken] {
        guard let re = try? NSRegularExpression(pattern: "<\\s*(/?)\\s*([a-zA-Z][a-zA-Z0-9-]*)([^>]*)>", options: []) else { return [] }
        let ns = html as NSString
        return re.matches(in: html, range: NSRange(location: 0, length: ns.length)).map { m in
            TagToken(range: m.range,
                     closing: ns.substring(with: m.range(at: 1)) == "/",
                     name: ns.substring(with: m.range(at: 2)).lowercased(),
                     attrs: m.range(at: 3).length > 0 ? ns.substring(with: m.range(at: 3)) : "")
        }
    }

    /// 按标签配对取出容器内部 HTML（微信正文是大量嵌套 div，不能用首个 </div> 截断）
    private static func balancedInner(_ html: String, tag: String, where match: (String) -> Bool) -> String? {
        let ts = tokens(in: html)
        guard let start = ts.firstIndex(where: { !$0.closing && $0.name == tag && match($0.attrs) }) else { return nil }
        var depth = 1
        for i in (start + 1)..<ts.count where ts[i].name == tag {
            depth += ts[i].closing ? -1 : 1
            if depth == 0 {
                let from = ts[start].range.upperBound
                let len = ts[i].range.location - from
                guard len > 0 else { return nil }
                return (html as NSString).substring(with: NSRange(location: from, length: len))
            }
        }
        return nil
    }

    private static let keptTags: Set<String> = [
        "p", "div", "section", "span", "br", "hr", "h1", "h2", "h3", "h4", "h5", "h6",
        "ul", "ol", "li", "blockquote", "pre", "code", "strong", "b", "em", "i", "u",
        "sub", "sup", "table", "thead", "tbody", "tr", "td", "th", "figure", "figcaption",
        "a", "img",
    ]

    private static func cleanHTML(_ fragment: String, baseURL: URL) -> String {
        var s = fragment
        for tag in ["script", "style", "noscript", "iframe", "svg", "form", "button", "nav",
                    "footer", "header", "aside", "select", "textarea", "video", "audio"] {
            s = removeBlocks(s, tag: tag)
        }
        let ns = s as NSString
        var out = ""
        var cursor = 0
        for t in tokens(in: s) {
            if t.range.location > cursor {
                out += ns.substring(with: NSRange(location: cursor, length: t.range.location - cursor))
            }
            cursor = t.range.upperBound
            switch t.name {
            case "img" where !t.closing:
                guard let src = imageSrc(t.attrs), let abs = absolute(src, base: baseURL) else { continue }
                let alt = attr("alt", in: t.attrs) ?? ""
                out += "<img src=\"\(escapeAttr(abs))\" alt=\"\(escapeAttr(alt))\">"
            case "a" where !t.closing:
                let href = attr("href", in: t.attrs).flatMap { absolute($0, base: baseURL) }
                out += href.map { "<a href=\"\(escapeAttr($0))\">" } ?? "<a>"
            case "br" where !t.closing:
                out += "<br>"
            case "hr" where !t.closing:
                out += "<hr>"
            default:
                if keptTags.contains(t.name) { out += t.closing ? "</\(t.name)>" : "<\(t.name)>" }
            }
        }
        if cursor < ns.length { out += ns.substring(from: cursor) }
        out = out.replacingOccurrences(of: "[ \\t]+\\n", with: "\n", options: .regularExpression)
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func removeBlocks(_ s: String, tag: String) -> String {
        var out = s.replacingOccurrences(
            of: "(?is)<\\s*\(tag)\\b[^>]*>[\\s\\S]*?<\\s*/\\s*\(tag)\\s*>",
            with: "", options: .regularExpression)
        out = out.replacingOccurrences(of: "(?i)<\\s*/?\\s*\(tag)\\b[^>]*>", with: "", options: .regularExpression)
        return out
    }

    private static func imageSrc(_ attrs: String) -> String? {
        for key in ["data-src", "data-original", "data-lazy-src", "data-original-src", "src"] {
            if let v = attr(key, in: attrs), !v.isEmpty { return v }
        }
        return nil
    }

    private static func absolute(_ raw: String, base: URL) -> String? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if s.hasPrefix("data:") { return s }
        if s.hasPrefix("//") { return "https:" + s }
        if let u = URL(string: s, relativeTo: base), u.scheme != nil { return u.absoluteString }
        return nil
    }

    private static func attr(_ name: String, in attrs: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        let pattern = "(?i)(?:^|\\s)\(escaped)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))"
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: attrs, range: NSRange(location: 0, length: (attrs as NSString).length)) else { return nil }
        let ns = attrs as NSString
        for i in 1...3 where m.range(at: i).location != NSNotFound {
            return decodeEntities(ns.substring(with: m.range(at: i)))
        }
        return nil
    }

    static func plainText(from html: String) -> String {
        var s = html
        s = s.replacingOccurrences(of: "(?i)<\\s*br\\s*/?>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)</\\s*(p|div|section|h[1-6]|li|tr|blockquote|figure)\\s*>",
                                   with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)<img[^>]*alt=\"([^\"]*)\"[^>]*>",
                                   with: " [$1] ", options: .regularExpression)
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        s = decodeEntities(s)
        return s.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    private static func firstCapture(_ s: String, pattern: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern,
                                                options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return nil }
        let ns = s as NSString
        guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges > 1, m.range(at: 1).location != NSNotFound else { return nil }
        return decodeEntities(ns.substring(with: m.range(at: 1)))
    }

    private static func decodeEntities(_ s: String) -> String {
        var out = s
        let named = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"",
                     "&#39;": "'", "&apos;": "'", "&mdash;": "—", "&ndash;": "–",
                     "&ldquo;": "“", "&rdquo;": "”", "&lsquo;": "‘", "&rsquo;": "’",
                     "&hellip;": "…", "&times;": "×", "&middot;": "·"]
        for (k, v) in named { out = out.replacingOccurrences(of: k, with: v) }
        guard let re = try? NSRegularExpression(pattern: "&#(x[0-9a-fA-F]+|[0-9]+);") else { return out }
        let ns = out as NSString
        for m in re.matches(in: out, range: NSRange(location: 0, length: ns.length)).reversed() {
            let raw = ns.substring(with: m.range(at: 1))
            let value = raw.hasPrefix("x") ? Int(raw.dropFirst(), radix: 16) : Int(raw)
            guard let value, let scalar = Unicode.Scalar(value) else { continue }
            out = (out as NSString).replacingCharacters(in: m.range, with: String(scalar))
        }
        return out
    }

    private static func escapeAttr(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    // MARK: - 图片本地化（阅读页 CSP 只允许 flib:// 与 data:）

    static func localizeImages(in html: String, id: String, figsDir: URL, referer: String) async -> (html: String, names: [String]) {
        let urls = imageURLs(in: html)
        guard !urls.isEmpty else { return (html, []) }
        let dir = figsDir.appendingPathComponent(id, isDirectory: true)
        var downloaded: [Int: String] = [:]
        await withTaskGroup(of: (Int, String?).self) { group in
            for (index, raw) in urls.prefix(60).enumerated() {
                group.addTask {
                    let name = await saveImage(raw, index: index, dir: dir, referer: referer)
                    return (index, name)
                }
            }
            for await (index, name) in group where name != nil { downloaded[index] = name }
        }
        let encodedID = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        let ns = html as NSString
        var out = ""
        var cursor = 0
        var imageIndex = 0
        for t in tokens(in: html) {
            if t.range.location > cursor {
                out += ns.substring(with: NSRange(location: cursor, length: t.range.location - cursor))
            }
            cursor = t.range.upperBound
            if t.name == "img", !t.closing {
                let src = imageSrc(t.attrs) ?? ""
                let alt = escapeAttr(attr("alt", in: t.attrs) ?? "")
                if src.lowercased().hasPrefix("http") {
                    let idx = imageIndex
                    imageIndex += 1
                    if let name = downloaded[idx] {
                        out += "<img src=\"flib://figs/\(encodedID)/\(name)\" alt=\"\(alt)\">"
                    } else if !alt.isEmpty {
                        out += "<span>[\(alt)]</span>"
                    }
                } else if !src.isEmpty {
                    out += "<img src=\"\(escapeAttr(src))\" alt=\"\(alt)\">"
                }
                continue
            }
            switch t.name {
            case "a" where !t.closing:
                out += "<a href=\"\(escapeAttr(attr("href", in: t.attrs) ?? ""))\">"
            case "br" where !t.closing:
                out += "<br>"
            case "hr" where !t.closing:
                out += "<hr>"
            default:
                if keptTags.contains(t.name) { out += t.closing ? "</\(t.name)>" : "<\(t.name)>" }
            }
        }
        if cursor < ns.length { out += ns.substring(from: cursor) }
        return (out, downloaded.values.sorted())
    }

    static func imageURLs(in html: String) -> [String] {
        tokens(in: html).compactMap { t in
            guard t.name == "img", !t.closing, let src = imageSrc(t.attrs),
                  src.lowercased().hasPrefix("http") else { return nil }
            return src
        }
    }

    private static func saveImage(_ raw: String, index: Int, dir: URL, referer: String) async -> String? {
        guard let url = URL(string: raw), url.scheme?.hasPrefix("http") == true else { return nil }
        var req = URLRequest(url: url)
        req.setValue(safariUA, forHTTPHeaderField: "User-Agent")
        req.setValue(referer, forHTTPHeaderField: "Referer")
        req.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: req), !data.isEmpty else { return nil }
        let ext = imageExtension(url: url, contentType: (response as? HTTPURLResponse)?
            .value(forHTTPHeaderField: "Content-Type"))
        let name = String(format: "img-%02d.%@", index + 1, ext)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: dir.appendingPathComponent(name), options: .atomic)
            return name
        } catch { return nil }
    }

    private static func imageExtension(url: URL, contentType: String?) -> String {
        if let fmt = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "wx_fmt" })?.value {
            if ["jpeg", "jpg", "png", "gif", "webp"].contains(fmt.lowercased()) { return fmt.lowercased() }
        }
        let ext = url.pathExtension.lowercased()
        if ["jpg", "jpeg", "png", "gif", "webp"].contains(ext) { return ext }
        if contentType?.contains("png") == true { return "png" }
        if contentType?.contains("gif") == true { return "gif" }
        if contentType?.contains("webp") == true { return "webp" }
        return "jpg"
    }

    // MARK: - 文字版 PDF 归档（供 PDF 原文阅读、按页翻译、AI 编目取文本）

    static func pdfData(_ article: WebArticle) throws -> (data: Data, pages: Int) {
        let body = article.bodyHTML
            .replacingOccurrences(of: "(?i)<img[^>]*>", with: "", options: .regularExpression)
        let markup = """
        <html><head><meta charset="utf-8"><style>
        body{font-family:"Songti SC",Georgia,serif;font-size:11pt;line-height:1.6;color:#111}
        h1{font-size:19pt;line-height:1.35}h2{font-size:14pt}h3{font-size:12pt}
        p{margin:0 0 .7em}blockquote{color:#555;border-left:2px solid #999;padding-left:10px}
        .meta{color:#666;font-size:9pt;margin-bottom:18px}
        </style></head><body>
        <h1>\(esc(article.title))</h1>
        <p class="meta">\(esc(article.site)) · \(esc(article.author)) · \(esc(article.publishedDate))<br>\(esc(article.url))</p>
        \(body)</body></html>
        """
        let formatter = UIMarkupTextPrintFormatter(markupText: markup)
        let page = CGRect(x: 0, y: 0, width: 595.28, height: 841.89)   // A4 @ 72pt
        let renderer = UIPrintPageRenderer()
        renderer.setValue(NSValue(cgRect: page), forKey: "paperRect")
        renderer.setValue(NSValue(cgRect: page.insetBy(dx: 36, dy: 36)), forKey: "printableRect")
        renderer.addPrintFormatter(formatter, startingAtPageAt: 0)
        let pages = max(1, renderer.numberOfPages)
        let out = NSMutableData()
        UIGraphicsBeginPDFContextToData(out, page, nil)
        for i in 0..<pages {
            UIGraphicsBeginPDFPage()
            renderer.drawPage(at: i, in: UIGraphicsGetPDFContextBounds())
        }
        UIGraphicsEndPDFContext()
        guard out.length > 0 else { throw WebImportError.pdf }
        return (out as Data, pages)
    }

    private static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
