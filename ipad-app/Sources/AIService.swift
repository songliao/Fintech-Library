import Foundation
import PDFKit
import UIKit
import Observation

enum AIError: LocalizedError {
    case noToken
    case noPDF
    case http(String)
    case empty
    var errorDescription: String? {
        switch self {
        case .noToken: return String(localized: "No API key yet. Choose a provider in Settings, add a key and try again.")
        case .noPDF: return String(localized: "The original PDF can't be read.")
        case .http(let m): return String(localized: "AI service error: \(m)")
        case .empty: return String(localized: "The model returned nothing. Please try again.")
        }
    }
}

@Observable
final class AIJob {
    enum Phase { case idle, extract, chunks, assemble, render, done, failed }
    var phase: Phase = .idle
    var chunkDone = 0
    var chunkTotal = 0
    var chars = 0
    var detail: String?
    var error: String?
}

/// 线程安全的超时标记
final class WatchdogFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var marked = false
    func mark() { lock.lock(); marked = true; lock.unlock() }
    func isMarked() -> Bool { lock.lock(); defer { lock.unlock() }; return marked }
}

private actor ChunkQueue {
    private var next = 0
    private let total: Int
    init(total: Int) { self.total = total }
    func take() -> Int? {
        guard next < total else { return nil }
        defer { next += 1 }
        return next
    }
}

private actor ChunkResults {
    private var map: [Int: String] = [:]
    func set(_ i: Int, _ s: String) { map[i] = s }
    func joined() -> String { map.sorted { $0.key < $1.key }.map(\.value).joined(separator: "\n") }
}

enum AIService {
    static let systemPrompt = [
        "你是专业的学术文献排版引擎。把用户给出的论文文本片段转换为可供直接阅读的语义化 HTML 片段。",
        "要求：1) 忠实保留原文全部实质内容（正文、公式、表格、脚注），不摘要、不省略、不编造、不翻译；",
        "2) 用 h2/h3 恢复章节层级并保留原章节编号；3) 段落用 p，列表用 ul/ol；",
        "4) 数学公式一律重建为标准 LaTeX：行内公式用 \\( ... \\)，独立公式单独成行用 \\[ ... \\]，公式编号用 \\tag{原编号}；只使用 KaTeX 支持的常见命令（frac、sqrt、sum、int、hat、bar、mathbf、mathrm、mathbb、begin{matrix}/pmatrix/bmatrix/cases/aligned 等），禁止 \\newcommand、\\def 与自定义宏；多行方程组写成 \\[ \\begin{aligned} ... \\end{aligned} \\]，整组只有一个编号时把 \\tag 写在 \\end{aligned} 之后；每行各有编号时改用 \\[ \\begin{align} ... \\end{align} \\]，每行末尾写该行的 \\tag；每行用 \\\\ 换行（最后一行不加）、用 & 标对齐点，禁止 eqnarray / multline / flalign / equation 环境和 \\label、\\intertext，禁止把方程组放进 \\( ... \\)、<pre>、<code> 或裸写 \\begin{...}；公式内部不得出现任何 HTML 标签（包括 <br>），小于号写 \\lt、大于号写 \\gt；过长的推导在等号或加号处断行，每行尽量短，避免整组公式宽到需要横向滚动；",
        "5) 表格与可表格化的图表数据一律用 table/thead/tbody/tr/th/td 重建，保留表头与单位，不得把表格写成公式；",
        "6) 原文的插图、曲线图、示意图等视觉图版不是公式：在图题出现处输出 <figure class=\"ai-figure\" data-page=\"N\"><figcaption>图编号与图题（原文 caption）</figcaption><p class=\"fig-desc\">依据正文描述用一两句话说明该图展示的内容与结论，不编造数据</p></figure>，其中 N 为该图所在页码（依据文本中的 [[PAGE n]] 页标记）；不要试图用公式或 ASCII 画模仿图形；",
        "7) 文本中的 [[PAGE n]] 是页码标记：不出现在输出里，仅用于确定 data-page；",
        "8) 清除页眉页脚、页码、行号、断行连字符等排版噪声，把被 PDF 拆断的句子合并回完整段落；",
        "9) 只输出 HTML 片段本身：不要 markdown 代码围栏、不要解释、不要 html/head/body 标签；",
        "10) 原文语言保持不变（英文论文输出英文内容）；",
        "11) 标题与章节标题末尾的脚注角标（*、†、‡、上标数字、[n]、(n)）以及紧随其后的角标说明文字都是排版噪声，输出时删除，不要并入标题；",
        "12) 生成的表格、公式与图片不得超出正文宽度，长内容用内部可横向滚动的容器承载，不要让整页出现横向滚动。",
    ].joined(separator: "\n")

    /// 归纳、解读、回答等 AI 产出的语言跟随界面：中文界面出简体中文，其余出英文（逐段翻译的目标语言不变，仍为中文）
    static var outputLanguage: String {
        (Bundle.main.preferredLocalizations.first ?? "en").hasPrefix("zh") ? "Simplified Chinese" : "English"
    }

    /// 字数上限按中文定；英文同样内容约需 3 倍字符
    static func limit(_ n: Int) -> Int { outputLanguage == "English" ? n * 3 : n }

    static var provider: AIProvider { .current }
    static var model: String {
        let p = provider
        return UserDefaults.standard.string(forKey: "aiModel.\(p.rawValue)") ?? p.defaultModel
    }
    static var currentToken: String? {
#if DEBUG
        if FakeAI.enabled { return "fake" }
#endif
        return Keychain.token(for: provider.rawValue)
    }

    @MainActor
    static func reflow(id: String, store: LibraryStore, job: AIJob) async {
        job.phase = .extract
        job.error = nil
        job.chunkDone = 0
        do {
            guard let token = AIService.currentToken else { throw AIError.noToken }
            guard let pdf = PDFDocument(url: store.pdfURL(id)) else { throw AIError.noPDF }
            var pagesText = ""
            for i in 0..<pdf.pageCount {
                pagesText += "[[PAGE \(i + 1)]]\n" + (pdf.page(at: i)?.string ?? "") + "\n"
            }
            job.chars = pagesText.count
            let chunks = splitChunks(pagesText, limit: 14000, maxChunks: 20)
            let truncated = chunks.count >= 20 && pagesText.count > chunks.joined().count
            job.chunkTotal = chunks.count
            job.phase = .chunks

            let queue = ChunkQueue(total: chunks.count)
            let results = ChunkResults()
            try await withThrowingTaskGroup(of: Void.self) { group in
                for _ in 0..<min(3, chunks.count) {
                    group.addTask {
                        while let i = await queue.take() {
                            try Task.checkCancellation()
                            let out = try await callChunk(token: token, text: chunks[i]) { msg in
                                Task { @MainActor in job.detail = msg }
                            }
                            await results.set(i, out)
                            await MainActor.run { job.chunkDone += 1 }
                        }
                    }
                }
                try await group.waitForAll()
            }
            try Task.checkCancellation()
            job.phase = .assemble
            var html = await results.joined()
            html = sanitize(html)
            guard !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AIError.empty }

            job.phase = .render
            var figs: [String: [AICacheMeta.FigRef]] = [:]
            let pages = figurePages(html)
            let figDir = store.figsURL(id)
            try? FileManager.default.removeItem(at: figDir)
            try? FileManager.default.createDirectory(at: figDir, withIntermediateDirectories: true)
            for p in pages {
                guard let page = pdf.page(at: p - 1) else { continue }
                let bounds = page.bounds(for: .mediaBox)
                let scale = 1600 / max(bounds.width, 1)
                let size = CGSize(width: 1600, height: bounds.height * scale)
                let img = page.thumbnail(of: size, for: .mediaBox)
                guard let data = img.jpegData(compressionQuality: 0.85) else { continue }
                let name = "page-\(p).jpg"
                try? data.write(to: figDir.appendingPathComponent(name), options: .atomic)
                figs[String(p)] = [AICacheMeta.FigRef(name: name, w: Int(size.width), h: Int(size.height))]
            }
            let meta = AICacheMeta(
                v: 2, model: model, createdAt: Date().timeIntervalSince1970 * 1000,
                chunks: chunks.count, pages: pdf.pageCount, chars: pagesText.count,
                truncated: truncated, figs: figs
            )
            store.writeCache(id, html: html, meta: meta)
            job.phase = .done
        } catch is CancellationError {
            job.phase = .idle
        } catch {
            job.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            job.phase = .failed
        }
    }

    static func splitChunks(_ text: String, limit: Int, maxChunks: Int) -> [String] {
        var chunks: [String] = []
        var current: [Substring] = []
        var count = 0
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if count + line.count + 1 > limit && !current.isEmpty {
                // 每块单独交给模型重排：切在公式中间，两块各拿到半个方程组，都还原不出来
                let cut = safeCut(current, next: line, minHead: limit / 2)
                chunks.append(current[..<cut].map { $0 + "\n" }.joined())
                current = Array(current[cut...])
                count = current.reduce(0) { $0 + $1.count + 1 }
                if chunks.count >= maxChunks { current = []; break }
            }
            current.append(line)
            count += line.count + 1
        }
        if !current.isEmpty && chunks.count < maxChunks { chunks.append(current.map { $0 + "\n" }.joined()) }
        return chunks.isEmpty ? [text] : chunks
    }

    /// 从块尾往回找最近的安全切点：页码标记之前，或一句话结束、下一行另起一句的地方；找不到就按原位置切。
    static func safeCut(_ lines: [Substring], next: Substring, minHead: Int) -> Int {
        func startsSentence(_ line: Substring) -> Bool {
            let t = line.drop { $0 == " " || $0 == "\t" }
            guard let first = t.first else { return true }
            return t.hasPrefix("[[PAGE ") || first.isUppercase || !first.isASCII
        }
        func endsSentence(_ line: Substring) -> Bool {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard let last = t.last else { return true }
            return ".?!。？！".contains(last)
        }
        var head = lines.reduce(0) { $0 + $1.count + 1 }
        var k = lines.count
        while k > 0 && head >= minHead {
            let following = k < lines.count ? lines[k] : next
            if following.hasPrefix("[[PAGE ") { return k }
            if endsSentence(lines[k - 1]) && startsSentence(following) { return k }
            k -= 1
            head -= lines[k].count + 1
        }
        return lines.count
    }

    static func callChunk(token: String, text: String, onEvent: (@Sendable (String) -> Void)? = nil) async throws -> String {
        var body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": text],
            ],
            "temperature": 0.2,
            "max_tokens": 16000,
            "stream": true,
        ]
        if provider == .deepseek {
            body["thinking"] = ["type": "disabled"]
            body["stream_options"] = ["include_usage": true]
        }
        var lastErr: Error = AIError.empty
        for attempt in 0..<2 {
            do {
                var req = URLRequest(url: URL(string: provider.apiBaseURL + "/chat/completions")!)
                req.httpMethod = "POST"
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                req.timeoutInterval = 240
                req.httpBody = try JSONSerialization.data(withJSONObject: body)
                onEvent?(String(localized: "Connecting to \(provider.displayName)…"))
                // 连接看门狗：20 秒未收到响应头即判定网络不通（区别于用户取消）
                let timedOut = WatchdogFlag()
                let streamTask = Task { try await URLSession.shared.bytes(for: req) }
                let watchdog = Task {
                    try? await Task.sleep(nanoseconds: 20_000_000_000)
                    timedOut.mark()
                    streamTask.cancel()
                }
                let stream: URLSession.AsyncBytes
                let response: URLResponse
                do {
                    (stream, response) = try await streamTask.value
                } catch is CancellationError {
                    watchdog.cancel()
                    if timedOut.isMarked() {
                        throw AIError.http(String(localized: "Can't connect to \(provider.apiBaseURL) (no response in 20 seconds). If a proxy or VPN is on, turn it off or switch servers, then try again"))
                    }
                    throw CancellationError()
                }
                watchdog.cancel()
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status != 200 {
                    var msg = "HTTP \(status)"
                    var raw = ""
                    for try await line in stream.lines { raw += line }
                    if let obj = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
                       let err = obj["error"] as? [String: Any],
                       let m = err["message"] as? String { msg = m }
                    let e = AIError.http(msg)
                    if (status == 429 || status >= 500) && attempt == 0 { lastErr = e; continue }
                    throw e
                }
                var out = ""
                var reasoning = 0
                var lastReport = -1
                for try await line in stream.lines {
                    try Task.checkCancellation()
                    guard line.hasPrefix("data: ") else { continue }
                    let payload = String(line.dropFirst(6))
                    if payload == "[DONE]" { break }
                    guard let obj = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any] else { continue }
                    AIUsage.record(obj, kind: .reader)
                    guard let choices = obj["choices"] as? [[String: Any]],
                          let delta = choices.first?["delta"] as? [String: Any] else { continue }
                    if let think = delta["reasoning_content"] as? String {
                        reasoning += think.count
                        if reasoning - lastReport >= 300 {
                            lastReport = reasoning
                            onEvent?(String(localized: "Model is thinking: \(reasoning) characters…"))
                        }
                        continue
                    }
                    if let piece = delta["content"] as? String {
                        if out.isEmpty { onEvent?(String(localized: "Started writing")) }
                        out += piece
                        if out.count - lastReport >= 500 {
                            lastReport = reasoning + out.count
                            onEvent?(String(localized: "\(out.count) characters written…"))
                        }
                    }
                }
                if out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw AIError.empty }
                return out
            } catch let e as AIError {
                if attempt == 0, case .http = e { lastErr = e; continue }
                throw e
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if attempt == 0 { lastErr = error; continue }
                throw error
            }
        }
        throw lastErr
    }

    static func sanitize(_ html: String) -> String {
        var s = html
        let patterns = [
            "<script\\b[\\s\\S]*?</script\\s*>",
            "<iframe\\b[\\s\\S]*?</iframe\\s*>",
            "<object\\b[\\s\\S]*?</object\\s*>",
            "<embed\\b[^>]*>",
            "\\son\\w+\\s*=\\s*\"[^\"]*\"",
            "\\son\\w+\\s*=\\s*'[^']*'",
            "javascript:",
        ]
        for p in patterns {
            if let re = try? NSRegularExpression(pattern: p, options: [.caseInsensitive]) {
                s = re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
            }
        }
        return s
    }

    static func figurePages(_ html: String) -> [Int] {
        guard let re = try? NSRegularExpression(pattern: "data-page=\"(\\d{1,4})\"") else { return [] }
        let matches = re.matches(in: html, range: NSRange(html.startIndex..., in: html))
        var seen = Set<Int>()
        var out: [Int] = []
        for m in matches {
            guard let r = Range(m.range(at: 1), in: html), let p = Int(html[r]), !seen.contains(p) else { continue }
            seen.insert(p)
            out.append(p)
        }
        return out.sorted()
    }
}

// MARK: - AI 元数据识别（导入后自动 / 详情页手动）

enum MetadataError: LocalizedError {
    case badJSON(String)
    case noText
    var errorDescription: String? {
        switch self {
        case .badJSON(let m): return String(localized: "The AI result could not be parsed: \(m)")
        case .noText: return String(localized: "The PDF doesn't contain enough text to complete the details")
        }
    }
}

extension AIService {
    static let analyzePrompt = [
        "你是学术文献库的「AI 文献管理员」（第一层：分类、归档、基本信息提取）。本次调用一并产出第二层「AI 投研」的归纳（摘要、主要内容与结论），两层以字段区分、互不混同。阅读给出的文献开头文本，输出严格的 JSON 对象（不要任何解释、不要 markdown 围栏）：",
        "{\"title\":\"…\",\"authors\":[\"…\"],\"year\":2024,\"doi\":\"…\",\"publisher\":\"…\",\"publishedDate\":\"YYYY-MM-DD\",\"venue\":\"…\",\"sourceURL\":\"…\",\"type\":\"…\",\"topics\":[\"…\"],\"keywords\":[\"…\"],\"abstractZh\":\"…\",\"tldr\":\"…\",\"suggestedTopic\":\"…\",\"confidence\":80,\"reason\":\"…\",\"methods\":[\"…\"]}",
        "字段要求：",
        "0) 先补全文献元数据：title 为准确标题，不得包含标题末尾的脚注角标（*、†、‡、上标数字、[n]、(n)），也不要把角标对应的脚注说明文字并入标题；authors 为作者数组，保留原文姓名与顺序；year 为出版年份；doi 只填纯 DOI（不要 https://doi.org/ 前缀）；publisher 为出版方或机构；publishedDate 优先填完整日期，信息不足时填年份或年月；venue 为期刊、会议、出版社或发布站点；sourceURL 填 DOI 链接、出版社、期刊或官方来源链接。只在原文或高置信度公开来源中能够确认时填写，无法确认的字符串字段填空、year 填 null，严禁猜测或编造。",
        "1) type：文献体裁，只能取以下之一 —— paper（学术论文）、book（书籍/专著/教材章节）、lecture（讲义/课程笔记）、slides（幻灯片/演示）、web（网页文章/博客）、poster（海报）、article（行业文章/评论）。依据文本风格判断：公式与参考文献密集为论文；连续教程式叙述、章末习题为书籍/讲义；大量项目符号与提纲为幻灯片；口语化营销叙述为网页/行业文章。",
        "2) topics：必填。从文本中提炼 1～3 个研究主题（中文，简洁具体，反映核心研究对象或方法，如\"因子模拟组合\"、\"随机矩阵\"、\"波动率预测\"），不要套用泛化词，不要留空数组。",
        "3) keywords：3～6 个关键词（保留原文语言，专业术语保持英文原样）。",
        "4) abstractZh（AI 投研归纳）：150～280 字中文，先用两到三句概括主要内容（研究对象、数据与方法），再另起一行以「核心结论：」分条列出 2～3 条原文明确给出的结论；只归纳原文，不添加外部观点、不套话。",
        "5) tldr：一句话中文速览，不超过 60 字，说清这篇文献做了什么、得到什么。",
        "6) suggestedTopic：归档建议。输入开头的 [[LIBRARY TOPICS]] 列出了书库现有主题；优先从中原样选一个最合适的；都不合适时才给出一个新主题名（中文，简洁具体）。",
        "7) confidence：对 suggestedTopic 的把握，0～100 的整数；reason：不超过 40 字的中文理由，只依据原文。",
        "8) methods：1～3 个研究方法标签（中文短语，如\"Fama-MacBeth 回归\"、\"收缩估计\"），用于找出方法相同的文献。",
    ].joined(separator: "\n")

    /// 编目 / 投研提示词按中文产出写成；界面不是中文时，用这一行覆盖产出语言
    static var languageNote: String {
        outputLanguage == "English"
            ? "[[OUTPUT LANGUAGE]] Write topics, abstractZh, tldr, suggestedTopic (if new), reason and methods in English, whatever the instructions above say about Chinese. Use \"Key findings:\" instead of the Chinese label.\n\n"
            : ""
    }

    /// 非流式调用，返回 assistant 文本
    static func jsonCall(token: String, system: String, user: String, maxTokens: Int, usage: AIUsage.Kind) async throws -> String {
#if DEBUG
        if FakeAI.enabled { return try await FakeAI.json(system: system, user: user) }
        if ProcessInfo.processInfo.environment["FLIB_UI_TEST"] == "1" {
            throw AIError.http("UI 测试模式已禁用网络请求")
        }
#endif
        var body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user],
            ],
            "temperature": 0.2,
            "max_tokens": maxTokens,
        ]
        if provider == .deepseek {
            body["response_format"] = ["type": "json_object"]
        }
        var lastErr: Error = AIError.empty
        for attempt in 0..<2 {
            do {
                var req = URLRequest(url: URL(string: provider.apiBaseURL + "/chat/completions")!)
                req.httpMethod = "POST"
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                req.timeoutInterval = 240
                req.httpBody = try JSONSerialization.data(withJSONObject: body)
                let (data, response) = try await URLSession.shared.data(for: req)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard status == 200 else {
                    var msg = "HTTP \(status)"
                    if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let err = obj["error"] as? [String: Any], let m = err["message"] as? String { msg = m }
                    let e = AIError.http(msg)
                    if (status == 429 || status >= 500) && attempt == 0 { lastErr = e; continue }
                    throw e
                }
                guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw AIError.empty }
                AIUsage.record(obj, kind: usage)
                guard let choices = obj["choices"] as? [[String: Any]],
                      let message = choices.first?["message"] as? [String: Any],
                      let content = message["content"] as? String,
                      !content.isEmpty else { throw AIError.empty }
                return content
            } catch let e as AIError {
                if attempt == 0, case .http = e { lastErr = e; continue }
                throw e
            } catch {
                try Task.checkCancellation()
                if attempt == 0 { lastErr = error; continue }
                throw error
            }
        }
        throw lastErr
    }

    /// 联通测试：最小 chat 调用，返回模型回复文本
    static func testConnection(provider: AIProvider, model: String, token: String) async throws -> String {
#if DEBUG
        if ProcessInfo.processInfo.environment["FLIB_UI_TEST"] == "1" {
            throw AIError.http("UI 测试模式已禁用网络请求")
        }
#endif
        let body: [String: Any] = [
            "model": model,
            "messages": [["role": "user", "content": "请只回复两个字符：OK"]],
            "max_tokens": 16,
            "stream": false,
        ]
        var req = URLRequest(url: URL(string: provider.apiBaseURL + "/chat/completions")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 30
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            var msg = "HTTP \(status)"
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let err = obj["error"] as? [String: Any], let m = err["message"] as? String { msg = m }
            throw AIError.http(msg)
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else { throw AIError.empty }
        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func stripJSONFence(_ text: String) -> String {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("```") {
            t = String(t.dropFirst(3))
            if let nl = t.firstIndex(of: "\n") { t = String(t[t.index(after: nl)...]) }
            if let range = t.range(of: "```", options: .backwards) { t = String(t[..<range.lowerBound]) }
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 识别体裁/主题/关键词/中文摘要 并写回 Doc
    @MainActor
    static func analyzeMetadata(id: String, store: LibraryStore) async throws {
        guard let token = AIService.currentToken else { throw AIError.noToken }
        guard let doc = store.data.docs[id] else { throw AIError.noPDF }
        guard let pdf = PDFDocument(url: store.pdfURL(id)) else { throw AIError.noPDF }
        var sample = ""
        var extracted = ""
        for i in 0..<min(8, pdf.pageCount) {
            let pageText = pdf.page(at: i)?.string ?? ""
            extracted += pageText + "\n"
            sample += "[[PAGE \(i + 1)]]\n" + pageText + "\n"
        }
        guard extracted.trimmingCharacters(in: .whitespacesAndNewlines).count >= 80 else { throw MetadataError.noText }
        if sample.count > 12000 { sample = String(sample.prefix(12000)) }

        let topicNames = store.knowledge.topics.map(\.name)
        let header = "[[LIBRARY TOPICS]]\n" + (topicNames.isEmpty ? "（暂无）" : topicNames.joined(separator: "；")) + "\n\n"
        let raw = try await jsonCall(token: token, system: analyzePrompt, user: Self.languageNote + header + sample, maxTokens: 2000, usage: .catalog)
        let cleaned = stripJSONFence(raw)
        guard let obj = try? JSONSerialization.jsonObject(with: Data(cleaned.utf8)) as? [String: Any] else {
            throw MetadataError.badJSON(String(cleaned.prefix(120)))
        }
        let rawType = obj["type"] as? String ?? ""
        let validTypes = DocType.allCases.map(\.rawValue)
        let newType = validTypes.contains(rawType) ? rawType : doc.type
        let topicList = obj["topics"] as? [String] ?? []
        let keywordList = obj["keywords"] as? [String] ?? []
        var topics = Array(topicList.prefix(4)).filter { !$0.isEmpty }
        let keywords = Array(keywordList.prefix(6))
        // 回退：模型偶发漏报主题时，用前两个关键词充当主题
        if topics.isEmpty {
            topics = Array(keywords.prefix(2))
        }
        let abstractZh = (obj["abstractZh"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let title = TitleCleanup.clean(obj["title"] as? String ?? "")
        let rawAuthors: [String]
        if let list = obj["authors"] as? [String] {
            rawAuthors = list
        } else if let text = obj["authors"] as? String {
            rawAuthors = text.components(separatedBy: ";；，,")
        } else {
            rawAuthors = []
        }
        let authors = rawAuthors
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !["unknown", "n/a", "none", "null", "未知", "佚名"].contains($0.lowercased()) }
        let rawDOI = (obj["doi"] as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "(?i)^https?://(dx\\.)?doi\\.org/", with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?i)^doi\\s*:\\s*", with: "", options: .regularExpression)
        let doi = rawDOI.range(of: "^10\\.\\d{4,9}/\\S+$", options: .regularExpression) != nil ? rawDOI : ""
        let publisher = (obj["publisher"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let publishedDate = (obj["publishedDate"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let venue = (obj["venue"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let rawSourceURL = (obj["sourceURL"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let sourceComponents = URLComponents(string: rawSourceURL)
        let sourceURL = sourceComponents?.host != nil
            && (sourceComponents?.scheme.map({ $0.lowercased() }) == "http" || sourceComponents?.scheme.map({ $0.lowercased() }) == "https")
            ? (sourceComponents?.user == nil && sourceComponents?.password == nil ? sourceComponents?.url?.absoluteString ?? "" : "")
            : ""
        let currentYear = Calendar.current.component(.year, from: Date())
        let year = (obj["year"] as? Int ?? Int(publishedDate.prefix(4)))
            .flatMap { ($0 >= 1000 && $0 <= currentYear + 2) ? $0 : nil }

        // T-A1：一句话 + 归档建议 + 方法标签；字段缺失时降级为没有建议，不影响编目
        let tldr = (obj["tldr"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let suggestedName = (obj["suggestedTopic"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let confidence = (obj["confidence"] as? Int) ?? (obj["confidence"] as? Double).map { Int($0) }
        let reason = (obj["reason"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let methods = (obj["methods"] as? [String] ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let isPending = doc.triageStatus != .accepted
        let suggestedTopicId = suggestedName.isEmpty ? nil
            : store.knowledge.topics.first { KnowledgeMigration.normalized($0.name) == KnowledgeMigration.normalized(suggestedName) }?.id
        let suggestedNew = (suggestedTopicId == nil && !suggestedName.isEmpty) ? suggestedName : nil

        store.update(id) { d in
            if !tldr.isEmpty { d.tldr = String(tldr.prefix(limit(60))) }
            if !methods.isEmpty { d.methods = Array(methods.prefix(3)) }
            if isPending, d.triageStatus != .accepted {
                var t = d.triage ?? Triage(status: .pending)
                t.suggestedTopicId = suggestedTopicId
                t.suggestedNewTopic = suggestedNew
                t.confidence = suggestedName.isEmpty ? nil : confidence.map { min(100, max(0, $0)) }
                t.reason = reason.isEmpty ? nil : String(reason.prefix(limit(40)))
                d.triage = t
            }
            let fallbackTitle = (d.id as NSString).deletingPathExtension
            if title.count > 2 && (d.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || d.title == fallbackTitle) {
                d.title = title
            }
            if d.authors.isEmpty && !authors.isEmpty { d.authors = authors }
            if d.year == nil, let year, year >= 1000, year <= 3000 { d.year = year }
            if (d.doi ?? "").isEmpty && !doi.isEmpty { d.doi = doi }
            if (d.publisher ?? "").isEmpty && !publisher.isEmpty { d.publisher = publisher }
            if (d.publishedDate ?? "").isEmpty && !publishedDate.isEmpty { d.publishedDate = publishedDate }
            if d.venue.isEmpty && !venue.isEmpty { d.venue = venue }
            if (d.sourceURL ?? "").isEmpty && !sourceURL.isEmpty { d.sourceURL = sourceURL }
            if (d.type.isEmpty || d.type == "paper") && newType != d.type { d.type = newType }
            // 待整理的文献不直接归档，由用户在「待整理」里确认（V3）
            if !isPending {
                for topic in topics where !d.topics.contains(topic) {
                    d.topics.append(topic)
                }
                d.topics = Array(d.topics.prefix(8))
            }
            if !keywords.isEmpty {
                for keyword in keywords where !d.tags.contains(keyword) {
                    d.tags.append(keyword)
                }
            }
            if (d.abstractZh ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !abstractZh.isEmpty {
                d.abstractZh = abstractZh
            }
        }
    }

    /// 串行批量识别（导入后自动触发）
    @MainActor
    static func analyzeBatch(ids: [String], store: LibraryStore) async {
        for id in ids {
            store.aiAnalyzing.insert(id)
        }
        // 待整理的文献在卡片内显示编目状态与重试，不再叠加提示条
        let inInbox = ids.allSatisfy { store.data.docs[$0]?.triageStatus != .accepted }
        var failed = 0
        for id in ids {
            defer { store.aiAnalyzing.remove(id) }
            do {
                store.aiFailed[id] = nil
                try await analyzeMetadata(id: id, store: store)
            } catch is CancellationError {
                return
            } catch {
                store.aiFailed[id] = error
                failed += 1
                if failed == 1 && !inInbox { store.toast(String(localized: "AI cataloging failed: \(error.localizedDescription)"), kind: .danger) }
            }
        }
        // D-3：编目补全了标题 / 作者 / 年份后，重新解析引用关系
        store.refreshCitations()
        if inInbox { return }
        if failed == 0 {
            store.toast(String(localized: "AI librarian finished: filed, with source and basic details completed"), kind: .success)
        } else {
            store.toast(String(localized: "AI librarian finished. \(failed) of \(ids.count) papers failed (you can retry from the details page)."), kind: .danger)
        }
    }

    // MARK: - 第二层 · AI投研（独立的归纳能力）

    static let researchPrompt = [
        "你是学术文献库的「AI 投研」分析师（第二层：摘要、主要内容与结论归纳）。阅读给出的文献开头文本，输出严格的 JSON 对象（不要任何解释、不要 markdown 围栏）：",
        "{\"abstractZh\":\"…\"}",
        "要求：150～280 字中文，先用两到三句概括主要内容（研究对象、数据与方法），再另起一行以「核心结论：」分条列出 2～3 条原文明确给出的结论；只归纳原文，不添加外部观点、不套话。",
    ].joined(separator: "\n")

    /// 只重做第二层归纳，不触碰第一层的元数据字段；由详情页「重新归纳」主动触发。
    @MainActor
    static func researchBrief(id: String, store: LibraryStore) async throws {
        guard let token = AIService.currentToken else { throw AIError.noToken }
        guard store.data.docs[id] != nil,
              let pdf = PDFDocument(url: store.pdfURL(id)) else { throw AIError.noPDF }
        var sample = ""
        var extracted = ""
        for i in 0..<min(8, pdf.pageCount) {
            let pageText = pdf.page(at: i)?.string ?? ""
            extracted += pageText + "\n"
            sample += "[[PAGE \(i + 1)]]\n" + pageText + "\n"
        }
        guard extracted.trimmingCharacters(in: .whitespacesAndNewlines).count >= 80 else { throw MetadataError.noText }
        if sample.count > 12000 { sample = String(sample.prefix(12000)) }

        let raw = try await jsonCall(token: token, system: researchPrompt, user: Self.languageNote + sample, maxTokens: 900, usage: .catalog)
        let cleaned = stripJSONFence(raw)
        guard let obj = try? JSONSerialization.jsonObject(with: Data(cleaned.utf8)) as? [String: Any],
              let brief = (obj["abstractZh"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !brief.isEmpty else {
            throw MetadataError.badJSON(String(cleaned.prefix(120)))
        }
        store.update(id) { $0.abstractZh = brief }
    }
}

// MARK: - 按页对照翻译（书籍模式）

extension AIService {
    static let translatePrompt = [
        "你是「AI 翻译」引擎（第三层：逐段翻译）。把给出的学术论文/书籍单页文本逐段翻译为简体中文。",
        "输出严格的 JSON 对象：{\"segments\":[{\"orig\":\"原文段落\",\"trans\":\"中文翻译\"},…]}",
        "要求：",
        "1) 按原文自然段落切分，orig 与 trans 一一对应；不要合并、不要拆分、不要省略任何段落（包括标题行、图注、表格说明、脚注）。",
        "2) 数学公式（$…$、\\(…\\)、LaTeX 命令）原样保留，绝不翻译。",
        "3) 特定专业术语与专有名词保留英文原样；首次出现时可写作 \"中文（English）\" 形式。",
        "4) 代码、参考文献条目、URL 原样保留。",
        "5) 章节标题也要翻译并单独成段。",
        "6) 译文忠实原文，不摘要、不增译。",
    ].joined(separator: "\n")

    struct PageSegment: Codable {
        var orig: String
        var trans: String
    }

    struct PageTranslation: Codable {
        var segments: [PageSegment]
        var model: String
        var createdAt: Double
    }

    /// 单页对照翻译（含缓存读写）
    @MainActor
    static func translatePage(id: String, page: Int, store: LibraryStore, useCache: Bool = true, onEvent: (@MainActor (String) -> Void)? = nil) async throws -> PageTranslation {
        if useCache, let cached = loadPageTranslation(id: id, page: page, store: store) {
            return cached
        }
        guard let token = AIService.currentToken else { throw AIError.noToken }
        guard let pdf = PDFDocument(url: store.pdfURL(id)), let pdfPage = pdf.page(at: page - 1),
              let text = pdfPage.string, !text.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw AIError.noPDF
        }
        let docTitle = store.data.docs[id]?.title ?? id
        onEvent?(String(localized: "Connecting to \(provider.displayName), translating page \(page) (\(text.count) characters)…"))
        let raw = try await jsonCall(token: token, system: translatePrompt, user: "文献标题：\(docTitle)\n\n以下为第 \(page) 页文本：\n\n\(text)", maxTokens: 12000, usage: .reader)
        let cleaned = stripJSONFence(raw)
        guard let obj = try? JSONSerialization.jsonObject(with: Data(cleaned.utf8)) as? [String: Any],
              let segs = obj["segments"] as? [[String: Any]] else {
            throw MetadataError.badJSON(String(cleaned.prefix(120)))
        }
        let segments = segs.compactMap { d -> PageSegment? in
            guard let o = d["orig"] as? String, let t = d["trans"] as? String,
                  !o.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return PageSegment(orig: o, trans: t)
        }
        guard !segments.isEmpty else { throw AIError.empty }
        let translation = PageTranslation(segments: segments, model: model, createdAt: Date().timeIntervalSince1970)
        savePageTranslation(translation, id: id, page: page, store: store)
        return translation
    }
}
