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
    var rating: Int
    var favorite: Bool
    var notes: String
    var pages: Int
    var modifiedAt: Double?
    /// AI 生成的中文摘要
    var abstractZh: String?

    enum CodingKeys: String, CodingKey {
        case title, authors, year, type, venue, topics, tags, abstract, status, rating, favorite, notes, pages, modifiedAt, abstractZh
    }

    init(id: String, title: String, authors: [String], year: Int?, type: String, venue: String,
         topics: [String], tags: [String], abstract: String, status: String, rating: Int,
         favorite: Bool, notes: String, pages: Int) {
        self.id = id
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
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? "unread"
        rating = try c.decodeIfPresent(Int.self, forKey: .rating) ?? 0
        favorite = try c.decodeIfPresent(Bool.self, forKey: .favorite) ?? false
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        pages = try c.decodeIfPresent(Int.self, forKey: .pages) ?? 0
        modifiedAt = try c.decodeIfPresent(Double.self, forKey: .modifiedAt)
        abstractZh = try c.decodeIfPresent(String.self, forKey: .abstractZh)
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
        try c.encode(status, forKey: .status)
        try c.encode(rating, forKey: .rating)
        try c.encode(favorite, forKey: .favorite)
        try c.encode(notes, forKey: .notes)
        try c.encode(pages, forKey: .pages)
    }

    var authorLine: String { authors.joined(separator: " · ") }
    var topicColor: Color {
        topics.first.map { TopicMeta.color($0) } ?? Ink.gold
    }
}

struct LibraryData: Codable {
    var order: [String]
    var docs: [String: Doc]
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

enum TopicMeta {
    static let all: [(key: String, name: String, color: Color)] = [
        ("fmp", "因子模拟组合", Ink.gold),
        ("rmt", "随机矩阵与协方差清洗", Ink.cyan),
        ("risk", "风险平价与分散化", Ink.magenta),
        ("theory", "因子定价理论", Ink.violet),
    ]
    static func name(_ key: String) -> String {
        all.first(where: { $0.key == key })?.name ?? key
    }
    static func color(_ key: String) -> Color {
        all.first(where: { $0.key == key })?.color ?? Ink.gold
    }
}

enum SortKey: String, CaseIterable, Identifiable {
    case manual = "manual"
    case addedDesc = "added-desc"
    case yearDesc = "year-desc"
    case yearAsc = "year-asc"
    case title = "title"
    case pagesDesc = "pages-desc"
    case sizeDesc = "size-desc"
    case ratingDesc = "rating-desc"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .manual: return "自定义顺序"
        case .addedDesc: return "最近添加"
        case .yearDesc: return "年份 · 新→旧"
        case .yearAsc: return "年份 · 旧→新"
        case .title: return "标题 A→Z"
        case .pagesDesc: return "页数最多"
        case .sizeDesc: return "文件最大"
        case .ratingDesc: return "评分最高"
        }
    }
}

struct ViewState: Codable, Hashable {
    var query: String = ""
    var topic: String = "all"
    var status: String = "all"
    var type: String = "all"
    var sort: String = SortKey.manual.rawValue
    var layout: String = "grid"
}

struct SavedView: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var state: ViewState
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
}

struct AITarget: Identifiable, Hashable {
    var id: String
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