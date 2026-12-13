import Foundation
import SwiftUI

struct Doc: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var authors: [String]
    var year: Int?
    var type: String
    var venue: String
    var topics: [String]
    var tags: [String]
    var abstract: String
    var status: String
    /// 已弃用：星级评分功能已移除，保留编解码仅为兼容旧数据
    var rating: Int
    var favorite: Bool
    var notes: String
    var pages: Int
    var modifiedAt: Double?
    /// 最近一次打开阅读器的时间（决定「阅读中」与书库排序）
    var lastOpenedAt: Double?
    /// 已读比例 0...1，取阅读过程中的最大值
    var progress: Double?
    /// 第二层 AI投研 生成的中文归纳（主要内容 + 核心结论）
    var abstractZh: String?
    var doi: String?
    var publisher: String?
    var publishedDate: String?
    var sourceURL: String?
    // V3（schemaVersion 2）新增字段；旧版本 App 解码时忽略这些键，可直接回滚
    /// T-D1：所属主题实体 id。旧字段 `topics`（主题名）保留一个版本并与之同步
    var topicIds: [String]?
    /// T-D2：一句话速览（≤60 字）
    var tldr: String?
    /// T-D2：待整理状态与 AI 归档建议
    var triage: Triage?
    /// G-11：编目抽取的方法标签（地图「同方法」筛选）
    var methods: [String]?

    enum CodingKeys: String, CodingKey {
        case title, authors, year, type, venue, topics, tags, abstract, status, rating, favorite, notes, pages, modifiedAt, abstractZh
        case lastOpenedAt, progress
        case doi, publisher, publishedDate, sourceURL
        case topicIds, tldr, triage, methods
    }

    init(id: String, title: String, authors: [String], year: Int?, type: String, venue: String,
         topics: [String], tags: [String], abstract: String, status: String, rating: Int,
         favorite: Bool, notes: String, pages: Int, doi: String? = nil, publisher: String? = nil,
         publishedDate: String? = nil, sourceURL: String? = nil,
         lastOpenedAt: Double? = nil, progress: Double? = nil) {
        self.id = id
        self.lastOpenedAt = lastOpenedAt
        self.progress = progress
        self.title = title
        self.authors = authors
        self.year = year
        self.type = type
        self.venue = venue
        self.topics = topics
        self.tags = tags
        self.abstract = abstract
        self.status = status
        self.rating = rating
        self.favorite = favorite
        self.notes = notes
        self.pages = pages
        self.doi = doi
        self.publisher = publisher
        self.publishedDate = publishedDate
        self.sourceURL = sourceURL
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = ""
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        authors = try c.decodeIfPresent([String].self, forKey: .authors) ?? []
        year = try c.decodeIfPresent(Int.self, forKey: .year)
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? "paper"
        venue = try c.decodeIfPresent(String.self, forKey: .venue) ?? ""
        topics = try c.decodeIfPresent([String].self, forKey: .topics) ?? []
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        abstract = try c.decodeIfPresent(String.self, forKey: .abstract) ?? ""
        // 旧版本可能写入过 "reading"；现在「阅读中」由 lastOpenedAt 推导，只保留人工标记的「已读」
        let rawStatus = try c.decodeIfPresent(String.self, forKey: .status) ?? "unread"
        status = rawStatus == ReadStatus.read.rawValue ? ReadStatus.read.rawValue : ReadStatus.unread.rawValue
        rating = try c.decodeIfPresent(Int.self, forKey: .rating) ?? 0
        favorite = try c.decodeIfPresent(Bool.self, forKey: .favorite) ?? false
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        pages = try c.decodeIfPresent(Int.self, forKey: .pages) ?? 0
        modifiedAt = try c.decodeIfPresent(Double.self, forKey: .modifiedAt)
        lastOpenedAt = try c.decodeIfPresent(Double.self, forKey: .lastOpenedAt)
        progress = try c.decodeIfPresent(Double.self, forKey: .progress).map { min(1, max(0, $0)) }
        abstractZh = try c.decodeIfPresent(String.self, forKey: .abstractZh)
        doi = try c.decodeIfPresent(String.self, forKey: .doi)
        publisher = try c.decodeIfPresent(String.self, forKey: .publisher)
        publishedDate = try c.decodeIfPresent(String.self, forKey: .publishedDate)
        sourceURL = try c.decodeIfPresent(String.self, forKey: .sourceURL)
        topicIds = try c.decodeIfPresent([String].self, forKey: .topicIds)
        tldr = try c.decodeIfPresent(String.self, forKey: .tldr)
        // 未知的 triage 结构不应让整篇文献解码失败
        triage = try? c.decodeIfPresent(Triage.self, forKey: .triage)
        methods = try c.decodeIfPresent([String].self, forKey: .methods)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(title, forKey: .title)
        try c.encode(authors, forKey: .authors)
        try c.encodeIfPresent(year, forKey: .year)
        try c.encode(type, forKey: .type)
        try c.encode(venue, forKey: .venue)
        try c.encode(topics, forKey: .topics)
        try c.encode(tags, forKey: .tags)
        try c.encode(abstract, forKey: .abstract)
        try c.encodeIfPresent(abstractZh, forKey: .abstractZh)
        try c.encodeIfPresent(doi, forKey: .doi)
        try c.encodeIfPresent(publisher, forKey: .publisher)
        try c.encodeIfPresent(publishedDate, forKey: .publishedDate)
        try c.encodeIfPresent(sourceURL, forKey: .sourceURL)
        try c.encode(status, forKey: .status)
        try c.encode(rating, forKey: .rating)
        try c.encode(favorite, forKey: .favorite)
        try c.encode(notes, forKey: .notes)
        try c.encode(pages, forKey: .pages)
        try c.encodeIfPresent(modifiedAt, forKey: .modifiedAt)
        try c.encodeIfPresent(lastOpenedAt, forKey: .lastOpenedAt)
        try c.encodeIfPresent(progress, forKey: .progress)
        try c.encodeIfPresent(topicIds, forKey: .topicIds)
        try c.encodeIfPresent(tldr, forKey: .tldr)
        try c.encodeIfPresent(triage, forKey: .triage)
        try c.encodeIfPresent(methods, forKey: .methods)
    }

    /// G-34 统一简称
    var short: String { Abbrev.short(authors: authors, year: year, title: title) }
    var triageStatus: TriageStatus { triage?.status ?? .accepted }

    var authorLine: String { authors.joined(separator: " · ") }
    var topicColor: Color {
        topics.first.map { TopicMeta.color($0) } ?? Ink.gold
    }
    /// 阅读状态不再由人手动切换：已读靠人工标记，阅读中靠是否打开过阅读器推导
    var readState: ReadStatus {
        if status == ReadStatus.read.rawValue { return .read }
        return lastOpenedAt == nil ? .unread : .reading
    }
    var progressFraction: Double {
        if readState == .read { return 1 }
        return min(1, max(0, progress ?? 0))
    }
}

struct LibraryData: Codable {
    /// nil / 1 = V1.x 旧库；2 = V3 主题实体化之后（T-D9）
    var schemaVersion: Int?
    var order: [String]
    var docs: [String: Doc]

    init(schemaVersion: Int? = nil, order: [String], docs: [String: Doc]) {
        self.schemaVersion = schemaVersion
        self.order = order
        self.docs = docs
    }
}

enum DocType: String, CaseIterable, Identifiable {
    case paper, book, lecture, slides, web, poster, article
    var id: String { rawValue }
    var label: String {
        switch self {
        case .paper: return "论文"
        case .book: return "书籍"
        case .lecture: return "讲义"
        case .slides: return "幻灯片"
        case .web: return "网页"
        case .poster: return "海报"
        case .article: return "行业文章"
        }
    }
    var icon: String {
        switch self {
        case .paper: return "doc.text"
        case .book: return "book"
        case .lecture: return "text.book.closed"
        case .slides: return "rectangle.on.rectangle"
        case .web: return "safari"
        case .poster: return "photo.on.rectangle"
        case .article: return "newspaper"
        }
    }
}

enum ReadStatus: String, CaseIterable, Identifiable {
    case unread, reading, read
    var id: String { rawValue }
    var label: String {
        switch self {
        case .unread: return "待读"
        case .reading: return "阅读中"
        case .read: return "已读"
        }
    }
    var color: Color {
        switch self {
        case .unread: return Ink.faint
        case .reading: return Ink.gold
        case .read: return Ink.green
        }
    }
}

/// 研究主题/标签的颜色分配：任意主题键都能得到一个稳定且彼此错开的颜色
enum TopicMeta {
    static let palette: [Color] = [Ink.gold, Ink.cyan, Ink.magenta, Ink.violet, Ink.green, Ink.blue, Ink.amber, Ink.red]

    static func color(_ key: String) -> Color {
        let scalarSum = key.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return palette[scalarSum % palette.count]
    }
}

enum SortKey: String, CaseIterable, Identifiable {
    case openedDesc = "opened-desc"
    case manual = "manual"
    case addedDesc = "added-desc"
    case yearDesc = "year-desc"
    case yearAsc = "year-asc"
    case title = "title"
    case pagesDesc = "pages-desc"
    case sizeDesc = "size-desc"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .openedDesc: return "最近打开"
        case .manual: return "自定义顺序"
        case .addedDesc: return "最近添加"
        case .yearDesc: return "年份 · 新→旧"
        case .yearAsc: return "年份 · 旧→新"
        case .title: return "标题 A→Z"
        case .pagesDesc: return "页数最多"
        case .sizeDesc: return "文件最大"
        }
    }
}

struct AICacheMeta: Codable {
    var v: Int
    var model: String
    var createdAt: Double
    var chunks: Int
    var pages: Int
    var chars: Int
    var truncated: Bool
    var figs: [String: [FigRef]]
    struct FigRef: Codable {
        var name: String
        var w: Int?
        var h: Int?
    }
    var createdDate: Date { Date(timeIntervalSince1970: createdAt / 1000) }
}

struct PDFTarget: Identifiable, Hashable {
    var id: String
    var page: Int = 1
    /// 从「阅读 PDF 原文」入口进入：强制原文模式，忽略此前保存的翻译偏好
    var originalOnly = false
}

struct AITarget: Identifiable, Hashable {
    var id: String
    var reformat = false
}

func fmtBytes(_ n: Int64) -> String {
    let mb = Double(n) / 1_048_576
    if mb >= 1 { return String(format: "%.1f MB", mb) }
    return String(format: "%.0f KB", Double(n) / 1024)
}

func fmtDate(_ d: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "zh_CN")
    f.dateFormat = "yyyy-MM-dd"
    return f.string(from: d)
}

func htmlEscape(_ s: String) -> String {
    s.replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;")
        .replacingOccurrences(of: "\"", with: "&quot;")
        .replacingOccurrences(of: "'", with: "&#39;")
}