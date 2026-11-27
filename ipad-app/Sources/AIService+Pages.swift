import Foundation

// MARK: - 按页对照翻译：缓存与渲染

extension AIService {
    @MainActor
    static func loadPageTranslation(id: String, page: Int, store: LibraryStore) -> PageTranslation? {
        let url = store.pageTranslationURL(id, page: page)
        guard let raw = try? Data(contentsOf: url),
              let t = try? JSONDecoder().decode(PageTranslation.self, from: raw) else { return nil }
        return t
    }

    @MainActor
    static func savePageTranslation(_ t: PageTranslation, id: String, page: Int, store: LibraryStore) {
        let url = store.pageTranslationURL(id, page: page)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let raw = try? JSONEncoder().encode(t) {
            try? raw.write(to: url, options: .atomic)
        }
    }

    /// 对照 HTML：左原文右译文（窄屏自动堆叠），KaTeX 渲染公式
    static func pageCompareHTML(_ t: PageTranslation, docTitle: String, page: Int) -> String {
        func esc(_ raw: String) -> String {
            raw.replacingOccurrences(of: "&", with: "&amp;")
               .replacingOccurrences(of: "<", with: "&lt;")
               .replacingOccurrences(of: ">", with: "&gt;")
        }
        var rows = ""
        for seg in t.segments {
            rows += "<tr><td class=\"orig\">\(esc(seg.orig))</td><td class=\"trans\">\(esc(seg.trans))</td></tr>"
        }
        let css = """
        body{margin:0;padding:18px 14px;background:transparent;color:#d9d4c8;font:15px/1.75 -apple-system,'PingFang SC',sans-serif}
        table{border-collapse:collapse;width:100%}
        td{vertical-align:top;padding:12px 14px;border-top:1px solid rgba(255,255,255,.08)}
        td.orig{width:50%;color:#cfc9bc;border-right:1px solid rgba(215,165,72,.25);font-family:Georgia,'Times New Roman',serif}
        td.trans{color:#e9e4d8}
        @media (max-width: 740px){
          td{display:block;width:100%!important;border-right:none}
          td.trans{border-top:1px dashed rgba(215,165,72,.35);background:rgba(215,165,72,.05)}
        }
        h1{font:600 17px/1.4 -apple-system,'PingFang SC',sans-serif;color:#e9e4d8;margin:0 0 6px}
        .sub{font-size:11.5px;color:#8a8578;margin-bottom:14px}
        """
        let head = "<h1>\(docTitle) · 第 \(page) 页对照翻译</h1><div class=\"sub\">模型 \(t.model) · \(t.segments.count) 段 · 公式与术语保留原文</div><table>\(rows)</table>"
        let script = """
        <script src="flib://katex/katex.min.js"></script>
        <link rel="stylesheet" href="flib://katex/katex.min.css">
        <script src="flib://katex/auto-render.min.js"></script>
        <script>
        document.addEventListener("DOMContentLoaded", () => {
          try { renderMathInElement(document.body, {delimiters: [
            {left: "$$", right: "$$", display: true},
            {left: "\\\\[", right: "\\\\]", display: true},
            {left: "\\\\(", right: "\\\\)", display: false},
            {left: "$", right: "$", display: false}
          ], throwOnError: false}); } catch (e) {}
        });
        </script>
        """
        return "<style>\(css)</style>\(head)\(script)"
    }
}
