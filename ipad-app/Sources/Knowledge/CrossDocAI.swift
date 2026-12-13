import Foundation
import PDFKit
import Observation

// M4 跨文献 AI：T-A4 矩阵抽取、T-A5 横向综述、T-A6 问书库（RAG）、T-A7 追问、T-A8 一句话比较

extension AIService {
    /// 通用流式对话（OpenAI 兼容 SSE）。onDelta 在主线程收到累计文本
    static func streamChat(system: String, user: String, maxTokens: Int,
                           onDelta: @escaping @MainActor (String) -> Void) async throws -> String {
#if DEBUG
        if FakeAI.enabled { return try await FakeAI.stream(user: user, onDelta: onDelta) }
        if ProcessInfo.processInfo.environment["FLIB_UI_TEST"] == "1" {
            throw AIError.http("UI 测试模式已禁用网络请求")
        }
#endif
        guard let token = currentToken else { throw AIError.noToken }
        var body: [String: Any] = [
            "model": model,
            "messages": [["role": "system", "content": system], ["role": "user", "content": user]],
            "temperature": 0.2, "max_tokens": maxTokens, "stream": true,
        ]
        if provider == .deepseek { body["thinking"] = ["type": "disabled"] }
        var req = URLRequest(url: URL(string: provider.apiBaseURL + "/chat/completions")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 120
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (stream, response) = try await URLSession.shared.bytes(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            var raw = ""
            for try await line in stream.lines { raw += line }
            let msg = ((try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any])?["error"] as? [String: Any])?["message"] as? String
            throw AIError.http(msg ?? "HTTP \(status)")
        }
        var out = ""
        for try await line in stream.lines {
            try Task.checkCancellation()
            guard line.hasPrefix("data: ") else { continue }
            let payload = String(line.dropFirst(6))
            if payload == "[DONE]" { break }
            guard let obj = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any],
                  let delta = (obj["choices"] as? [[String: Any]])?.first?["delta"] as? [String: Any],
                  let piece = delta["content"] as? String else { continue }
            out += piece
            let snapshot = out
            await onDelta(snapshot)
        }
        guard !out.isEmpty else { throw AIError.empty }
        return out
    }

    static func jsonObject(system: String, user: String, maxTokens: Int) async throws -> [String: Any] {
        guard let token = currentToken else { throw AIError.noToken }
        let raw = try await jsonCall(token: token, system: system, user: user, maxTokens: maxTokens)
        guard let obj = try? JSONSerialization.jsonObject(with: Data(stripJSONFence(raw).utf8)) as? [String: Any] else {
            throw AIError.empty
        }
        return obj
    }
}

// MARK: - 文献矩阵（T-D6 / T-A4 / T-A5 / T-A8）

enum MatrixDefaults {
    static let dimensions = [
        MatrixDimension(key: "method", title: "方法"),
        MatrixDimension(key: "data", title: "数据与样本"),
        MatrixDimension(key: "finding", title: "核心结论"),
    ]
    static let notFound = "原文未提及"
}

@MainActor
@Observable
final class MatrixRunState {
    /// 正在抽取的格子（docId|dimKey）
    var running: Set<String> = []
    var failed: [String: Error] = [:]
    var synthesizing: Set<String> = []
    var synthesisFailed: [String: Error] = [:]
    var comparing: Set<String> = []
}

extension LibraryStore {
    func matrixSheet(_ topicId: String) -> MatrixSheet {
        var m = knowledge.matrix(for: topicId)
        if m.dimensions.isEmpty { m.dimensions = MatrixDefaults.dimensions }
        return m
    }

    /// 补齐缺失的格子：每篇文献一次调用（批量抽取所有缺失维度）；手动修改过的格子不覆盖
    func fillMatrix(_ topicId: String, force: Set<String> = []) {
        let sheet = matrixSheet(topicId)
        let docs = docs(inTopic: topicId)
        guard AIService.currentToken != nil else { return }
        for doc in docs {
            let missing = sheet.dimensions.filter { dim in
                let key = "\(doc.id)|\(dim.key)"
                if matrixRun.running.contains(key) { return false }
                if let cell = sheet.cells.first(where: { $0.key == key }) {
                    return force.contains(key) && cell.edited != true
                }
                return matrixRun.failed[key] == nil || force.contains(key)
            }
            guard !missing.isEmpty else { continue }
            extract(doc: doc, dims: missing, topicId: topicId)
        }
    }

    private func extract(doc: Doc, dims: [MatrixDimension], topicId: String) {
        let keys = dims.map { "\(doc.id)|\($0.key)" }
        for k in keys { matrixRun.running.insert(k); matrixRun.failed[k] = nil }
        let index = self.index
        let pdf = pdfURL(doc.id)
        Task { @MainActor in
            defer { for k in keys { matrixRun.running.remove(k) } }
            do {
                // T-D5 检索相关段落（只限这一篇）；没有索引时退回前几页
                var passages: [String] = []
                for dim in dims {
                    let hits = await index.hybrid(dim.title + " " + doc.title, docIds: [doc.id], limit: 4)
                    passages += hits.filter { $0.kind == .page }.map { "[p.\($0.page ?? 1)] \($0.text)" }
                }
                if passages.isEmpty {
                    passages = await Task.detached { SearchIndex.pageTexts(pdf).prefix(4).enumerated().map { "[p.\($0.offset + 1)] \(String($0.element.prefix(2500)))" } }.value
                }
                let user = """
                Paper: \(doc.title) (\(doc.short))
                Dimensions: \(dims.map { "\($0.key)=\($0.title)" }.joined(separator: "; "))
                Passages:
                \(Array(Set(passages)).prefix(14).joined(separator: "\n\n"))
                """
                let obj = try await AIService.jsonObject(system: Self.matrixPrompt, user: user, maxTokens: 900)
                let list = obj["cells"] as? [[String: Any]] ?? []
                var sheet = matrixSheet(topicId)
                for dim in dims {
                    let item = list.first { ($0["key"] as? String) == dim.key }
                    var value = (item?["value"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if value.isEmpty { value = MatrixDefaults.notFound }
                    let page = (item?["page"] as? Int) ?? (item?["page"] as? String).flatMap(Int.init)
                    sheet.cells.removeAll { $0.key == "\(doc.id)|\(dim.key)" && $0.edited != true }
                    if !sheet.cells.contains(where: { $0.key == "\(doc.id)|\(dim.key)" }) {
                        sheet.cells.append(MatrixCell(docId: doc.id, dimensionKey: dim.key, value: String(value.prefix(80)),
                                                      page: page, model: AIService.model, createdAt: nowStamp()))
                    }
                }
                sheet.synthesis = nil
                sheet.oneLiners = nil
                knowledge.saveMatrix(sheet)
            } catch {
                for k in keys { matrixRun.failed[k] = error }
            }
        }
    }

    static let matrixPrompt = [
        "You extract a literature comparison matrix. Use ONLY the given passages of one paper.",
        "For each requested dimension return a value in Simplified Chinese, at most 60 characters, and the page number it came from (the [p.N] tag).",
        "If the passages do not contain it, the value must be exactly \"原文未提及\" and page null.",
        "Return strict JSON: {\"cells\":[{\"key\":\"<dimension key>\",\"value\":\"...\",\"page\":3}]}",
    ].joined(separator: "\n")

    /// G-19：新增维度并为本主题所有文献抽取
    func addDimension(_ title: String, topicId: String) {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var sheet = matrixSheet(topicId)
        guard !sheet.dimensions.contains(where: { $0.title == name }) else { return }
        sheet.dimensions.append(MatrixDimension(key: "d-" + String(AtlasLayout.stableHash(name)), title: name))
        knowledge.saveMatrix(sheet)
        toast(String(localized: "AI 正在为 \(docs(inTopic: topicId).count) 篇文献抽取「\(name)」"))
        fillMatrix(topicId)
    }

    /// G-21：手动修改格子（重新抽取不覆盖）
    func editCell(topicId: String, docId: String, dimKey: String, value: String) {
        var sheet = matrixSheet(topicId)
        let key = "\(docId)|\(dimKey)"
        let page = sheet.cells.first { $0.key == key }?.page
        sheet.cells.removeAll { $0.key == key }
        sheet.cells.append(MatrixCell(docId: docId, dimensionKey: dimKey, value: value, page: page, model: nil,
                                      createdAt: nowStamp(), edited: true))
        sheet.synthesis = nil
        sheet.oneLiners = nil
        knowledge.saveMatrix(sheet)
    }

    func reextract(topicId: String, docId: String, dimKey: String) {
        var sheet = matrixSheet(topicId)
        let key = "\(docId)|\(dimKey)"
        // 「重新抽取」视为放弃手动修改
        sheet.cells.removeAll { $0.key == key }
        knowledge.saveMatrix(sheet)
        matrixRun.failed[key] = nil
        fillMatrix(topicId, force: [key])
        toast(String(localized: "正在重新抽取…"))
    }

    /// T-A5 横向综述（≤150 字，用简称引用）
    func synthesize(_ topicId: String) {
        let sheet = matrixSheet(topicId)
        let docs = docs(inTopic: topicId)
        guard !docs.isEmpty, sheet.synthesis == nil, !matrixRun.synthesizing.contains(topicId),
              AIService.currentToken != nil,
              docs.allSatisfy({ d in sheet.dimensions.allSatisfy { dim in sheet.cells.contains { $0.key == "\(d.id)|\(dim.key)" } } })
        else { return }
        matrixRun.synthesizing.insert(topicId)
        matrixRun.synthesisFailed[topicId] = nil
        let table = Self.markdown(sheet: sheet, docs: docs)
        Task { @MainActor in
            defer { matrixRun.synthesizing.remove(topicId) }
            do {
                let obj = try await AIService.jsonObject(system: Self.synthesisPrompt, user: table, maxTokens: 500)
                guard let text = obj["synthesis"] as? String, !text.isEmpty else { throw AIError.empty }
                var s = matrixSheet(topicId)
                s.synthesis = String(text.prefix(220))
                knowledge.saveMatrix(s)
            } catch {
                matrixRun.synthesisFailed[topicId] = error
            }
        }
    }

    static let synthesisPrompt = [
        "You write a cross-paper synthesis of a comparison table. Use ONLY the table; do not add outside opinions.",
        "Write Simplified Chinese, at most 150 characters. Cite papers by their short names exactly as they appear in the first column, wrapped in square brackets, e.g. [Fama 等 1993].",
        "Return strict JSON: {\"synthesis\":\"...\"}",
    ].joined(separator: "\n")

    /// T-A8 iPhone 一句话比较（单维度，≤40 字，与综述分开缓存）
    func compareOneLiner(_ topicId: String, dimKey: String) {
        let sheet = matrixSheet(topicId)
        let key = "\(topicId)|\(dimKey)"
        guard sheet.oneLiners?[dimKey] == nil, !matrixRun.comparing.contains(key), AIService.currentToken != nil else { return }
        let docs = docs(inTopic: topicId)
        let cells = docs.compactMap { d in sheet.cells.first { $0.key == "\(d.id)|\(dimKey)" }.map { "\(d.short): \($0.value)" } }
        guard cells.count == docs.count, !cells.isEmpty else { return }
        matrixRun.comparing.insert(key)
        Task { @MainActor in
            defer { matrixRun.comparing.remove(key) }
            let system = "Compare papers on one dimension using ONLY the given values. One sentence in Simplified Chinese, at most 40 characters. Return strict JSON: {\"compare\":\"...\"}"
            guard let obj = try? await AIService.jsonObject(system: system, user: cells.joined(separator: "\n"), maxTokens: 200),
                  let text = obj["compare"] as? String, !text.isEmpty else { return }
            var s = matrixSheet(topicId)
            var map = s.oneLiners ?? [:]
            map[dimKey] = String(text.prefix(60))
            s.oneLiners = map
            knowledge.saveMatrix(s)
        }
    }

    /// G-20 导出：Markdown 表格（含页码）
    static func markdown(sheet: MatrixSheet, docs: [Doc]) -> String {
        var out = "| " + ([String(localized: "文献")] + sheet.dimensions.map(\.title)).joined(separator: " | ") + " |\n"
        out += "|" + String(repeating: " --- |", count: sheet.dimensions.count + 1) + "\n"
        for d in docs {
            let row = sheet.dimensions.map { dim -> String in
                guard let c = sheet.cells.first(where: { $0.key == "\(d.id)|\(dim.key)" }) else { return "" }
                return c.value.replacingOccurrences(of: "|", with: "/") + (c.page.map { " (p.\($0))" } ?? "")
            }
            out += "| " + ([d.short] + row).joined(separator: " | ") + " |\n"
        }
        return out
    }

    static func csv(sheet: MatrixSheet, docs: [Doc]) -> String {
        func esc(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        var lines = [([String(localized: "文献"), String(localized: "标题")] + sheet.dimensions.flatMap { [$0.title, $0.title + " p."] }).map(esc).joined(separator: ",")]
        for d in docs {
            var row = [d.short, d.title]
            for dim in sheet.dimensions {
                let c = sheet.cells.first { $0.key == "\(d.id)|\(dim.key)" }
                row += [c?.value ?? "", c?.page.map(String.init) ?? ""]
            }
            lines.append(row.map(esc).joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - 问书库（T-D7 / T-A6 / T-A7）

/// 回答里的一段：文字 + 句末引用编号（从 1 开始；nil 表示无引用）
struct AnswerPart: Hashable {
    var text: String
    var cite: Int?
}

enum AnswerParser {
    /// 解析「句子[1][2]」形式的回答；引用编号映射到来源（去重后按首次出现排序）
    static func parse(_ raw: String) -> (parts: [AnswerPart], order: [Int]) {
        var parts: [AnswerPart] = []
        var order: [Int] = []
        var buf = ""
        var i = raw.startIndex
        while i < raw.endIndex {
            if raw[i] == "[", let close = raw[i...].firstIndex(of: "]"),
               let n = Int(raw[raw.index(after: i)..<close].trimmingCharacters(in: .whitespaces)) {
                if !order.contains(n) { order.append(n) }
                parts.append(AnswerPart(text: buf, cite: n))
                buf = ""
                i = raw.index(after: close)
                continue
            }
            buf.append(raw[i])
            i = raw.index(after: i)
        }
        if !buf.isEmpty { parts.append(AnswerPart(text: buf, cite: nil)) }
        return (parts, order)
    }

    /// 去掉流式输出末尾还没收完的「[1」
    static func stable(_ raw: String) -> String {
        if let open = raw.lastIndex(of: "["), !raw[open...].contains("]") { return String(raw[..<open]) }
        return raw
    }
}

@MainActor
@Observable
final class AskRun {
    enum Phase: Equatable { case idle, retrieving, generating, done, failed(String), noEvidence }
    var phase: Phase = .idle
    var found = 0
    var scopeCount = 0
    /// 正在生成的回答原文（流式）
    var streaming = ""
    var task: Task<Void, Never>?
}

extension LibraryStore {
    func scopeDocIds(_ scope: AskScope) -> [String] {
        switch scope.type {
        case .all: return data.order
        case .doc: return scope.ids.filter { data.docs[$0] != nil }
        case .topics:
            return data.order.filter { id in (data.docs[id]?.topicIds ?? []).contains { scope.ids.contains($0) } }
        }
    }

    static let askPrompt = [
        "You answer questions about a personal research library. Use ONLY the numbered passages provided.",
        "Answer in Simplified Chinese. End every sentence or claim with the number(s) of the passage(s) that support it, like [1] or [2][3]. Never make a claim without a citation.",
        "Keep it concise (at most 220 characters).",
        "If the passages do not contain enough information, reply with exactly NO_EVIDENCE and nothing else.",
    ].joined(separator: "\n")

    /// 提问：检索 → 流式生成 → 解析引用 → 写入会话（T-D7）→ 追问建议（T-A7）
    func ask(_ question: String, session: AskSession, run: AskRun, onUpdate: @escaping (AskSession) -> Void) {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        var s = session
        if s.messages.isEmpty { s.title = String(q.prefix(30)) }
        s.messages.append(AskMessage(id: UUID().uuidString, role: "user", text: q, citations: []))
        onUpdate(s)
        let ids = scopeDocIds(s.scope)
        run.scopeCount = ids.count
        run.found = 0
        run.streaming = ""
        run.phase = .retrieving
        run.task?.cancel()
        run.task = Task { @MainActor in
            let hits = await index.hybrid(q, docIds: Set(ids), limit: 8)
            run.found = hits.count
            guard !hits.isEmpty else {
                s.messages.append(AskMessage(id: UUID().uuidString, role: "assistant", text: "NO_EVIDENCE", citations: []))
                run.phase = .noEvidence
                onUpdate(s)
                knowledge.saveSession(s)
                return
            }
            run.phase = .generating
            let numbered = hits.enumerated().map { i, h in
                "[\(i + 1)] (\(data.docs[h.docId]?.short ?? h.docId), p.\(h.page ?? 1)) \(String(h.text.prefix(900)))"
            }.joined(separator: "\n\n")
            do {
                let raw = try await AIService.streamChat(system: Self.askPrompt, user: "Passages:\n\(numbered)\n\nQuestion: \(q)", maxTokens: 900) { text in
                    run.streaming = AnswerParser.stable(text)
                }
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.hasPrefix("NO_EVIDENCE") {
                    s.messages.append(AskMessage(id: UUID().uuidString, role: "assistant", text: "NO_EVIDENCE", citations: []))
                    run.phase = .noEvidence
                } else {
                    let citations = hits.map { Citation(docId: $0.docId, page: $0.page, segmentId: $0.ref, quote: $0.text) }
                    s.messages.append(AskMessage(id: UUID().uuidString, role: "assistant", text: trimmed, citations: citations))
                    run.phase = .done
                }
                run.streaming = ""
                onUpdate(s)
                knowledge.saveSession(s)
                if run.phase == .done { suggestFollowUps(question: q, answer: trimmed, session: s, onUpdate: onUpdate) }
            } catch is CancellationError {
                run.phase = .idle
            } catch {
                run.phase = .failed(error.localizedDescription)
                run.streaming = ""
                onUpdate(s)
            }
        }
    }

    private func suggestFollowUps(question: String, answer: String, session: AskSession, onUpdate: @escaping (AskSession) -> Void) {
        Task { @MainActor in
            let system = "Suggest 3 short follow-up questions in Simplified Chinese (each at most 20 characters) that the same library could answer. Return strict JSON: {\"followUps\":[\"...\",\"...\",\"...\"]}"
            guard let obj = try? await AIService.jsonObject(system: system, user: "Q: \(question)\nA: \(answer)", maxTokens: 200),
                  let list = obj["followUps"] as? [String] else { return }
            var s = session
            guard let last = s.messages.indices.last else { return }
            s.messages[last].followUps = Array(list.prefix(3)).map { String($0.prefix(24)) }
            onUpdate(s)
            knowledge.saveSession(s)
        }
    }
}
