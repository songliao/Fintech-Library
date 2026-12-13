import Foundation
import CryptoKit

// V3 知识层数据模型（TODO-V3 §5 T-D1…T-D7）。
// 所有实体都带 id + updatedAt，用于 iCloud 多端合并（见 KnowledgeMerge）。

protocol KnowledgeRecord: Codable, Identifiable, Equatable where ID == String {
    var id: String { get }
    var updatedAt: Double { get }
}

func nowStamp() -> Double { Date().timeIntervalSince1970 }

// MARK: - T-D1 主题实体

struct Topic: KnowledgeRecord, Hashable {
    var id: String
    var name: String
    /// 第 3.2 节主题色顺序的下标（循环使用）
    var colorIndex: Int
    var order: Int
    var createdAt: Double
    var updatedAt: Double

    /// 主题 id 由名称确定性生成：两台设备各自迁移同一份旧库时得到相同 id，避免 iCloud 合并后出现重复主题
    static func stableID(for name: String) -> String {
        let digest = SHA256.hash(data: Data(name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().utf8))
        return "t-" + digest.prefix(5).map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - T-D2 待整理

enum TriageStatus: String, Codable, CaseIterable {
    case pending, accepted, later
}

struct Triage: Codable, Hashable {
    var status: TriageStatus
    var suggestedTopicId: String?
    /// AI 建议新建的主题名：用户接受时才创建主题实体，避免侧栏出现空主题
    var suggestedNewTopic: String?
    /// 0–100
    var confidence: Int?
    var reason: String?
    var decidedAt: Double?
}

// MARK: - T-D3 知识卡

enum CardKind: String, Codable, CaseIterable {
    case excerpt, concept, question
}

struct CardSource: Codable, Hashable {
    var docId: String
    var page: Int?
    var segmentId: String?
    var quote: String?
}

struct KnowledgeCard: KnowledgeRecord, Hashable {
    var id: String
    var kind: CardKind
    var topicId: String?
    var text: String
    var aiGloss: String?
    var source: CardSource?
    var tags: [String]
    var docRefs: [String]
    var createdAt: Double
    var updatedAt: Double
    /// G-33：原文献被删除后卡片保留，并标注「原文已删除」
    var sourceDeleted: Bool?

    init(id: String = UUID().uuidString, kind: CardKind, topicId: String?, text: String,
         aiGloss: String? = nil, source: CardSource? = nil, tags: [String] = [], docRefs: [String] = [],
         createdAt: Double = nowStamp(), updatedAt: Double? = nil) {
        self.id = id
        self.kind = kind
        self.topicId = topicId
        self.text = text
        self.aiGloss = aiGloss
        self.source = source
        self.tags = tags
        self.docRefs = docRefs
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }
}

// MARK: - T-D4 关系

enum RelationKind: String, Codable {
    case cites
}

struct Relation: KnowledgeRecord, Hashable {
    var from: String
    var to: String
    var kind: RelationKind
    var confidence: Int?
    var evidence: String?
    var updatedAt: Double

    var id: String { "\(from)>\(to):\(kind.rawValue)" }

    enum CodingKeys: String, CodingKey { case from, to, kind, confidence, evidence, updatedAt }
}

// MARK: - T-D6 矩阵缓存

struct MatrixDimension: Codable, Hashable, Identifiable {
    var key: String
    /// 存盘用的列名：默认三列固定存中文，界面显示用 displayTitle
    var title: String
    var id: String { key }

    var displayTitle: String {
        switch key {
        case "method": return String(localized: "Method")
        case "data": return String(localized: "Data and sample")
        case "finding": return String(localized: "Key findings")
        default: return title
        }
    }
}

struct MatrixCell: Codable, Hashable {
    var docId: String
    var dimensionKey: String
    var value: String
    var page: Int?
    var model: String?
    var createdAt: Double
    /// 用户手动修改过：重新抽取不覆盖
    var edited: Bool?

    var key: String { "\(docId)|\(dimensionKey)" }

    /// 「原文未提及」是约定的存盘值，按界面语言显示
    var displayValue: String {
        value == MatrixDefaults.notFound ? String(localized: "Not mentioned in the paper") : value
    }
}

/// 一个主题一份：knowledge/matrix/{topicId}.json
struct MatrixSheet: KnowledgeRecord {
    var topicId: String
    var dimensions: [MatrixDimension]
    var cells: [MatrixCell]
    var synthesis: String?
    /// T-A8 iPhone 一句话比较（按维度，与横向综述分开缓存）
    var oneLiners: [String: String]?
    var updatedAt: Double

    var id: String { topicId }

    enum CodingKeys: String, CodingKey { case topicId, dimensions, cells, synthesis, oneLiners, updatedAt }
}

// MARK: - T-D7 问答记录

enum AskScopeType: String, Codable {
    case all, topics, doc
}

struct AskScope: Codable, Hashable {
    var type: AskScopeType
    var ids: [String]
}

struct Citation: Codable, Hashable {
    var docId: String
    var page: Int?
    var segmentId: String?
    var quote: String?
    /// 段落里直接支持回答的原句（由模型逐字摘出并校验存在），来源栏用黄色高亮
    var hit: String?
}

struct AskMessage: Codable, Hashable, Identifiable {
    var id: String
    var role: String
    var text: String
    var citations: [Citation]
    var followUps: [String]?
}

/// 一次对话一份：knowledge/ask/{id}.json
struct AskSession: KnowledgeRecord {
    var id: String
    var title: String
    var scope: AskScope
    var messages: [AskMessage]
    var createdAt: Double
    var updatedAt: Double
}

// MARK: - G-34 作者简称

enum Abbrev {
    /// 「第一作者姓 等 年份」，单作者为「作者 年份」；地图节点、引用 chip 等所有简称都用它
    static func short(authors: [String], year: Int?, title: String) -> String {
        let names = authors.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard let first = names.first else {
            let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
            let head = t.count > 18 ? String(t.prefix(18)) + "…" : t
            return [head, year.map(String.init)].compactMap { $0 }.joined(separator: " ")
        }
        let surname = surname(of: first)
        let yearPart = year.map { " \($0)" } ?? ""
        // 「Fama 等 1993」；英文界面为「Fama et al. 1993」
        return names.count > 1 ? String(localized: "\(surname) et al.\(yearPart)") : "\(surname)\(yearPart)"
    }

    static func surname(of name: String) -> String {
        if name.contains(",") {
            return name.split(separator: ",").first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? name
        }
        if name.unicodeScalars.contains(where: { $0.properties.isIdeographic }) {
            let compact = name.replacingOccurrences(of: " ", with: "")
            // 中文姓名：两到三字取首字为姓；更长（含复姓或外文音译）保持原样
            return (2...3).contains(compact.count) ? String(compact.prefix(1)) : compact
        }
        let parts = name.split(separator: " ").map(String.init)
        // 复合姓：「López de Prado」「van Beethoven」「von der Leyen」；西语的 de / del / y 前面还有一个姓
        let particles: Set<String> = ["de", "del", "della", "der", "den", "di", "da", "dos", "du", "la", "le", "van", "von", "y", "ter", "ten"]
        if let i = parts.firstIndex(where: { particles.contains($0) }), i > 0, i < parts.count - 1 {
            let start = ["de", "del", "y"].contains(parts[i]) && i >= 2 ? i - 1 : i
            return parts[start...].joined(separator: " ")
        }
        return parts.last ?? name
    }
}
