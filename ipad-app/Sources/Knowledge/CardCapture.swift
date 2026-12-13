import Foundation
import SwiftUI

/// 重排段落 → PDF 页码：用段落开头的文字在各页文本里查找；找不到时沿用上一段的页码
enum ReaderPageMap {
    static func build(blocks: [String], pages: [String]) -> [Int] {
        let normPages = pages.map(key)
        var out: [Int] = []
        var last = 1
        var cursor = 0
        for b in blocks {
            let probe = String(key(b).prefix(36))
            var found: Int?
            if probe.count >= 8 {
                // 先从当前页往后找（阅读顺序），再全局找
                for i in cursor..<normPages.count where normPages[i].contains(probe) { found = i; break }
                if found == nil { found = normPages.firstIndex { $0.contains(probe) } }
            }
            if let f = found {
                last = f + 1
                cursor = f
            }
            out.append(last)
        }
        return out
    }

    /// 只保留字母数字（含中文），统一小写，去掉断词连字符
    static func key(_ s: String) -> String {
        let joined = s.replacingOccurrences(of: "-\n", with: "").replacingOccurrences(of: "- ", with: "")
        return String(joined.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }
}

/// T-A3 知识卡 AI 解读的进行中 / 失败状态（只在本次运行内保存）
@MainActor
@Observable
final class CardGlossState {
    var running: Set<String> = []
    var failed: [String: Error] = [:]
}

extension LibraryStore {
    /// 收集段落为摘录卡（T-D3）：先出现原句，AI 解读随后补上（T-A3）
    @discardableResult
    func captureExcerpt(docId: String, segment: Int?, text: String, page: Int?, topicId: String?, section: String?) -> KnowledgeCard {
        let quote = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let card = KnowledgeCard(
            kind: .excerpt, topicId: topicId, text: quote,
            source: CardSource(docId: docId, page: page, segmentId: segment.map { "seg-\($0)" }, quote: quote),
            docRefs: [docId])
        knowledge.upsertCard(card)
        glossCard(card.id, section: section)
        return card
    }

    func glossCard(_ id: String, section: String?) {
        guard let card = knowledge.cards.first(where: { $0.id == id }) else { return }
        glossState.failed[id] = nil
        guard AIService.currentToken != nil else {
            glossState.failed[id] = AIError.noToken
            return
        }
        glossState.running.insert(id)
        Task { @MainActor in
            defer { glossState.running.remove(id) }
            do {
                let r = try await AIService.cardGloss(quote: card.source?.quote ?? card.text, section: section)
                guard var cur = knowledge.cards.first(where: { $0.id == id }) else { return }
                cur.aiGloss = r.gloss
                if let tag = r.tag, !cur.tags.contains(tag) { cur.tags = [tag] + cur.tags }
                knowledge.upsertCard(cur)
            } catch {
                glossState.failed[id] = error
            }
        }
    }

    /// 段落是否已收集：按 segmentId 匹配当前文献的摘录卡
    func capturedSegments(docId: String) -> Set<Int> {
        Set(knowledge.cards.compactMap { c -> Int? in
            guard c.source?.docId == docId, let sid = c.source?.segmentId, sid.hasPrefix("seg-") else { return nil }
            return Int(sid.dropFirst(4))
        })
    }
}

extension AIService {
    static var glossPrompt: String { [
        "You annotate a reader's knowledge card. Input: one paragraph quoted from a paper and the section it is in.",
        "Return strict JSON only: {\"gloss\":\"...\",\"tag\":\"...\"}.",
        "gloss: one sentence in \(AIService.outputLanguage), at most \(AIService.limit(50)) characters, explaining what the paragraph says. Use only the paragraph; no outside facts.",
        "tag: one short keyword (keep English technical terms as-is, otherwise \(AIService.outputLanguage), at most \(AIService.limit(12)) characters), no leading #.",
    ].joined(separator: "\n") }

    struct CardGloss {
        var gloss: String
        var tag: String?
    }

    static func cardGloss(quote: String, section: String?) async throws -> CardGloss {
        guard let token = currentToken else { throw AIError.noToken }
        let user = "Section: \(section ?? "-")\nParagraph:\n\(String(quote.prefix(2400)))"
        let raw = try await jsonCall(token: token, system: glossPrompt, user: user, maxTokens: 300, usage: .card)
        let cleaned = stripJSONFence(raw)
        guard let obj = try? JSONSerialization.jsonObject(with: Data(cleaned.utf8)) as? [String: Any],
              let gloss = (obj["gloss"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !gloss.isEmpty else {
            throw AIError.empty
        }
        let tag = (obj["tag"] as? String)?.trimmingCharacters(in: CharacterSet(charactersIn: "# ").union(.whitespacesAndNewlines))
        return CardGloss(gloss: String(gloss.prefix(AIService.limit(60))), tag: (tag?.isEmpty ?? true) ? nil : String(tag!.prefix(AIService.limit(12))))
    }
}
