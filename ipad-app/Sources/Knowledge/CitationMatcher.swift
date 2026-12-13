import Foundation
import PDFKit

/// T-A2 引用关系解析：从 PDF 的参考文献部分，把书库内的文献按 DOI / 标题 / 第一作者 + 年份模糊匹配出来。
/// 只建立书库内文献之间的关系（T-D4）。匹配在本机完成，不消耗 token。
enum CitationMatcher {
    struct Candidate: Hashable, Sendable {
        var id: String
        var title: String
        var surname: String
        var year: Int?
        var doi: String?
    }

    struct Match: Hashable {
        var id: String
        var confidence: Int
        var evidence: String
    }

    static let version = "v1"

    /// 参考文献部分：最后一个「References / Bibliography / 参考文献」标题之后；找不到时取最后 30% 文本
    static func referenceSection(_ pages: [String]) -> String {
        let full = pages.joined(separator: "\n")
        let pattern = #"(?im)^\s*(references|bibliography|works cited|literature cited|参考文献)\s*$"#
        if let re = try? NSRegularExpression(pattern: pattern),
           let last = re.matches(in: full, range: NSRange(full.startIndex..., in: full)).last,
           let r = Range(last.range, in: full) {
            return String(full[r.upperBound...])
        }
        let tailStart = full.index(full.startIndex, offsetBy: Int(Double(full.count) * 0.7))
        return String(full[tailStart...])
    }

    static func normalize(_ s: String) -> String {
        let joined = s.replacingOccurrences(of: "-\n", with: "").replacingOccurrences(of: "- ", with: "")
        var out = ""
        var lastSpace = true
        for ch in joined.lowercased() {
            if ch.isLetter || ch.isNumber {
                out.append(ch)
                lastSpace = false
            } else if !lastSpace {
                out.append(" ")
                lastSpace = true
            }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    private static let stop: Set<String> = ["the", "and", "for", "with", "from", "into", "via", "using", "based", "toward", "towards", "of", "in", "on", "a", "an"]

    static func match(references: String, candidates: [Candidate], selfID: String) -> [Match] {
        let rawLower = references.lowercased()
        let norm = normalize(references)
        guard !norm.isEmpty else { return [] }
        var out: [Match] = []
        for c in candidates where c.id != selfID {
            if let doi = c.doi?.lowercased(), doi.count > 6, rawLower.contains(doi) {
                out.append(Match(id: c.id, confidence: 98, evidence: "DOI \(doi)"))
                continue
            }
            let title = normalize(c.title)
            let words = title.split(separator: " ")
            let isCJK = title.unicodeScalars.contains { $0.properties.isIdeographic }
            if (isCJK && title.count >= 8) || words.count >= 4 {
                let probe = String(title.prefix(60))
                if norm.contains(probe) {
                    out.append(Match(id: c.id, confidence: 95, evidence: snippet(norm, around: probe)))
                    continue
                }
            }
            // 第一作者姓 + 年份 + 标题关键词在同一条目窗口内
            let surname = normalize(c.surname)
            guard surname.count >= 3, let year = c.year else { continue }
            let key = words.map(String.init).filter { $0.count >= 4 && !stop.contains($0) }
            guard !key.isEmpty else { continue }
            var searchFrom = norm.startIndex
            while let r = norm.range(of: surname, range: searchFrom..<norm.endIndex) {
                let end = norm.index(r.lowerBound, offsetBy: 260, limitedBy: norm.endIndex) ?? norm.endIndex
                let window = norm[r.lowerBound..<end]
                let hits = key.filter { window.contains($0) }.count
                if window.contains(String(year)) && Double(hits) / Double(key.count) >= 0.6 {
                    out.append(Match(id: c.id, confidence: 75, evidence: String(window.prefix(120))))
                    break
                }
                searchFrom = r.upperBound
            }
        }
        return out
    }

    private static func snippet(_ s: String, around probe: String) -> String {
        guard let r = s.range(of: probe) else { return probe }
        let start = s.index(r.lowerBound, offsetBy: -40, limitedBy: s.startIndex) ?? s.startIndex
        let end = s.index(r.upperBound, offsetBy: 20, limitedBy: s.endIndex) ?? s.endIndex
        return String(s[start..<end])
    }
}

extension LibraryStore {
    /// D-3：导入后自动解析引用；启动时也补跑没解析过的文献（按文件大小 + 书库篇数作签名）
    func refreshCitations(force: Set<String> = []) {
        let docs = data.order.compactMap { data.docs[$0] }
        let candidates = docs.map {
            CitationMatcher.Candidate(id: $0.id, title: $0.title, surname: $0.authors.first.map(Abbrev.surname(of:)) ?? "",
                                      year: $0.year, doi: $0.doi)
        }
        let defaults = UserDefaults.standard
        var jobs: [(id: String, url: URL, sig: String)] = []
        for d in docs {
            let url = pdfURL(d.id)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let sig = "\(CitationMatcher.version)|\(fileSize(d.id))|\(candidates.count)|\(AtlasLayout.stableHash(d.title))"
            if force.contains(d.id) || defaults.string(forKey: "citeSig.\(d.id)") != sig {
                jobs.append((d.id, url, sig))
            }
        }
        guard !jobs.isEmpty else { return }
        Task.detached(priority: .utility) {
            for job in jobs {
                let pages = SearchIndex.pageTexts(job.url)
                let refs = CitationMatcher.referenceSection(pages)
                let matches = CitationMatcher.match(references: refs, candidates: candidates, selfID: job.id)
                await MainActor.run {
                    guard self.data.docs[job.id] != nil else { return }
                    let current = Set(self.knowledge.cites(job.id))
                    if current != Set(matches.map(\.id)) {
                        self.knowledge.setCitations(from: job.id, to: matches.map { ($0.id, $0.confidence, $0.evidence) })
                    }
                    defaults.set(job.sig, forKey: "citeSig.\(job.id)")
                }
            }
        }
    }
}
