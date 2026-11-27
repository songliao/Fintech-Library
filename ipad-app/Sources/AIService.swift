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
        case .noToken: return "尚未配置 DeepSeek token。请到设置中填入本机 token 后重试。"
        case .noPDF: return "无法读取 PDF 原文。"
        case .http(let m): return "DeepSeek 接口错误：\(m)"
        case .empty: return "模型未返回内容，请重试。"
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
        "4) 数学公式一律重建为标准 LaTeX：行内公式用 \\( ... \\)，独立公式单独成行用 \\[ ... \\]，公式编号用 \\tag{原编号}；只使用 KaTeX 支持的常见命令（frac、sqrt、sum、int、hat、bar、mathbf、mathrm、mathbb、begin{matrix}/pmatrix/bmatrix/cases/aligned 等），禁止 \\newcommand、\\def 与自定义宏；",
        "5) 表格与可表格化的图表数据一律用 table/thead/tbody/tr/th/td 重建，保留表头与单位，不得把表格写成公式；",
        "6) 原文的插图、曲线图、示意图等视觉图版不是公式：在图题出现处输出 <figure class=\"ai-figure\" data-page=\"N\"><figcaption>图编号与图题（原文 caption）</figcaption><p class=\"fig-desc\">依据正文描述用一两句话说明该图展示的内容与结论，不编造数据</p></figure>，其中 N 为该图所在页码（依据文本中的 [[PAGE n]] 页标记）；不要试图用公式或 ASCII 画模仿图形；",
        "7) 文本中的 [[PAGE n]] 是页码标记：不出现在输出里，仅用于确定 data-page；",
        "8) 清除页眉页脚、页码、行号、断行连字符等排版噪声，把被 PDF 拆断的句子合并回完整段落；",
        "9) 只输出 HTML 片段本身：不要 markdown 代码围栏、不要解释、不要 html/head/body 标签；",
        "10) 原文语言保持不变（英文论文输出英文内容）。",
    ].joined(separator: "\n")

    static let baseURL = "https://api.deepseek.com"
    static var model: String {
        UserDefaults.standard.string(forKey: "deepseekModel") ?? "deepseek-flash"
    }

    @MainActor
    static func reflow(id: String, store: LibraryStore, job: AIJob) async {
        job.phase = .extract
        job.error = nil
        job.chunkDone = 0
        do {
            guard let token = Keychain.getToken() else { throw AIError.noToken }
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
        var current = ""
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if current.count + line.count + 1 > limit && !current.isEmpty {
                chunks.append(current)
                current = ""
                if chunks.count >= maxChunks { break }
            }
            current += line + "\n"
        }
        if !current.isEmpty && chunks.count < maxChunks { chunks.append(current) }
        return chunks.isEmpty ? [text] : chunks
    }

    static func callChunk(token: String, text: String, onEvent: (@Sendable (String) -> Void)? = nil) async throws -> String {
        let body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": text],
            ],
            "temperature": 0.2,
            "max_tokens": 16000,
            "thinking": ["type": "disabled"],
            "stream": true,
        ]
        var lastErr: Error = AIError.empty
        for attempt in 0..<2 {
            do {
                var req = URLRequest(url: URL(string: baseURL + "/chat/completions")!)
                req.httpMethod = "POST"
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                req.timeoutInterval = 240
                req.httpBody = try JSONSerialization.data(withJSONObject: body)
                onEvent?("连接 api.deepseek.com…")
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
                        throw AIError.http("无法连接 api.deepseek.com（20 秒无响应）。若设备开启了代理/VPN，请关闭或更换节点后重试")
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
                    guard let obj = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any],
                          let choices = obj["choices"] as? [[String: Any]],
                          let delta = choices.first?["delta"] as? [String: Any] else { continue }
                    if let think = delta["reasoning_content"] as? String {
                        reasoning += think.count
                        if reasoning - lastReport >= 300 {
                            lastReport = reasoning
                            onEvent?("模型思考中 \(reasoning) 字…")
                        }
                        continue
                    }
                    if let piece = delta["content"] as? String {
                        if out.isEmpty { onEvent?("已开始输出正文") }
                        out += piece
                        if out.count - lastReport >= 500 {
                            lastReport = reasoning + out.count
                            onEvent?("已生成 \(out.count) 字…")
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