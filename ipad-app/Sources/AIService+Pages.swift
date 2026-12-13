import Foundation

private actor ReflowBatchQueue {
    private var next = 0
    private let total: Int

    init(total: Int) { self.total = total }

    func take() -> Int? {
        guard next < total else { return nil }
        defer { next += 1 }
        return next
    }
}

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

    struct ReflowSegment: Codable, Sendable {
        var id: Int
        var orig: String
        var trans: String
    }

    struct ReflowTranslation: Codable, Sendable {
        var signature: String
        var segments: [ReflowSegment]
        var model: String
        var createdAt: Double
    }

    @MainActor
    static func loadReflowTranslation(id: String, meta: AICacheMeta, store: LibraryStore) -> ReflowTranslation? {
        let signature = "\(meta.v)-\(Int(meta.createdAt))"
        guard let raw = try? Data(contentsOf: store.reflowTranslationURL(id, signature: signature)),
              let translation = try? JSONDecoder().decode(ReflowTranslation.self, from: raw),
              translation.signature == signature else { return nil }
        return translation
    }

    @MainActor
    static func saveReflowTranslation(_ translation: ReflowTranslation, id: String, store: LibraryStore) {
        let url = store.reflowTranslationURL(id, signature: translation.signature)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let raw = try? JSONEncoder().encode(translation) {
            try? raw.write(to: url, options: .atomic)
        }
    }

    static let reflowTranslationPrompt = [
        "你是「AI 翻译」引擎（第三层：逐段翻译）。用户会给出带 id 的文本块数组，请逐块翻译为简体中文。",
        "输出严格 JSON：{\"segments\":[{\"id\":1,\"orig\":\"原文本\",\"trans\":\"中文译文\"},…]}。",
        "每个 id 必须原样返回，orig 必须与输入完全一致，segments 数量与输入相同，不得遗漏或合并。",
        "数学公式、LaTeX、代码、URL、参考文献编号原样保留；专业术语首次出现可写作中文（English）。",
        "忠实翻译，不摘要、不增译；章节标题、列表项、图注都单独翻译。",
    ].joined(separator: "\n")

    @MainActor
    static func translateReflow(id: String, html: String, meta: AICacheMeta, store: LibraryStore, useCache: Bool = true) async throws -> ReflowTranslation {
        let signature = "\(meta.v)-\(Int(meta.createdAt))"
        if useCache, let cached = loadReflowTranslation(id: id, meta: meta, store: store) { return cached }
        guard let token = currentToken else { throw AIError.noToken }
        let blocks = ReaderContent.translationBlocks(html)
        guard !blocks.isEmpty else { throw AIError.empty }

        var batches: [[ReaderContent.TranslationBlock]] = []
        var current: [ReaderContent.TranslationBlock] = []
        var chars = 0
        for block in blocks {
            if !current.isEmpty && chars + block.text.count > 9000 {
                batches.append(current)
                current = []
                chars = 0
            }
            current.append(block)
            chars += block.text.count
        }
        if !current.isEmpty { batches.append(current) }

        let queue = ReflowBatchQueue(total: batches.count)
        let partial = try await withThrowingTaskGroup(of: [Int: [ReflowSegment]].self) { group in
            for _ in 0..<min(3, batches.count) {
                group.addTask {
                    var output: [Int: [ReflowSegment]] = [:]
                    while let index = await queue.take() {
                        try Task.checkCancellation()
                        let batch = batches[index]
                        let payload = batch.map { ["id": $0.id, "orig": $0.text] }
                        let data = try JSONSerialization.data(withJSONObject: payload)
                        let user = String(decoding: data, as: UTF8.self)
                        let raw = try await jsonCall(token: token, system: reflowTranslationPrompt, user: user, maxTokens: 16000, usage: .reader)
                        let cleaned = stripJSONFence(raw)
                        guard let object = try? JSONSerialization.jsonObject(with: Data(cleaned.utf8)) as? [String: Any],
                              let values = object["segments"] as? [[String: Any]] else {
                            throw MetadataError.badJSON(String(cleaned.prefix(120)))
                        }
                        let segments = values.compactMap { value -> ReflowSegment? in
                            guard let segmentID = value["id"] as? Int,
                                  let orig = value["orig"] as? String,
                                  let trans = value["trans"] as? String,
                                  !trans.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                            return ReflowSegment(id: segmentID, orig: orig, trans: trans)
                        }
                        guard segments.count == batch.count,
                              Set(segments.map(\.id)) == Set(batch.map(\.id)) else {
                            throw MetadataError.badJSON(String(localized: "Some translated paragraphs are missing"))
                        }
                        let segmentByID = Dictionary(uniqueKeysWithValues: segments.map { ($0.id, $0) })
                        guard batch.allSatisfy({ segmentByID[$0.id]?.orig == $0.text }) else {
                            throw MetadataError.badJSON(String(localized: "The translated paragraphs don't match the original"))
                        }
                        output[index] = segments
                    }
                    return output
                }
            }
            var combined: [Int: [ReflowSegment]] = [:]
            for try await result in group {
                for (index, segments) in result { combined[index] = segments }
            }
            return combined
        }
        let segments = partial.sorted { $0.key < $1.key }.flatMap { $0.value.sorted { $0.id < $1.id } }
        let translation = ReflowTranslation(
            signature: signature,
            segments: segments,
            model: model,
            createdAt: Date().timeIntervalSince1970
        )
        saveReflowTranslation(translation, id: id, store: store)
        return translation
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
        let head = "<h1>\(docTitle) · \(String(localized: "Page \(page), side-by-side translation"))</h1><div class=\"sub\">\(String(localized: "Model \(t.model) · \(t.segments.count) segments · Formulas and terms kept as in the original"))</div><table>\(rows)</table>"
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
