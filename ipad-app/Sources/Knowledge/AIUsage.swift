import Foundation
import Observation

/// T-A9 / G-29：每月 AI 用量（按能力分类的 token 数）。只存在本机，不同步。
@MainActor
@Observable
final class AIUsage {
    /// 设置页展示的 5 类（G-29）。reader（重排与翻译）只记录、不展示，见 TODO §9 G-36。
    enum Kind: String, CaseIterable {
        case catalog, citation, card, matrix, ask
        case reader

        static let shown: [Kind] = [.catalog, .citation, .card, .matrix, .ask]
    }

    static let shared = AIUsage(defaults: .standard)
    static let storageKey = "aiUsage.v1"

    private let defaults: UserDefaults
    /// 月份（yyyy-MM）→ 类别 → tokens
    private(set) var months: [String: [String: Int]]

    init(defaults: UserDefaults) {
        self.defaults = defaults
        months = defaults.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode([String: [String: Int]].self, from: $0) } ?? [:]
    }

    func add(_ tokens: Int, kind: Kind, at date: Date = Date()) {
        guard tokens > 0 else { return }
        months[Self.monthKey(date), default: [:]][kind.rawValue, default: 0] += tokens
        // 只保留最近 12 个月
        for old in months.keys.sorted().dropLast(12) { months[old] = nil }
        if let raw = try? JSONEncoder().encode(months) { defaults.set(raw, forKey: Self.storageKey) }
    }

    func tokens(_ kind: Kind, at date: Date = Date()) -> Int {
        months[Self.monthKey(date)]?[kind.rawValue] ?? 0
    }

    func total(at date: Date = Date()) -> Int {
        Kind.shown.reduce(0) { $0 + tokens($1, at: date) }
    }

    /// 千 tokens，保留一位小数
    static func thousands(_ n: Int) -> String {
        String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), Double(n) / 1000)
    }

    static func monthKey(_ date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    /// 从 OpenAI 兼容响应里取 total_tokens（流式的最后一块、非流式的整个响应都带 usage）
    nonisolated static func tokens(in response: [String: Any]) -> Int? {
        guard let u = response["usage"] as? [String: Any] else { return nil }
        if let t = u["total_tokens"] as? Int { return t }
        let p = u["prompt_tokens"] as? Int, c = u["completion_tokens"] as? Int
        return p == nil && c == nil ? nil : (p ?? 0) + (c ?? 0)
    }

    nonisolated static func record(_ response: [String: Any], kind: Kind) {
        guard let t = tokens(in: response) else { return }
        Task { @MainActor in shared.add(t, kind: kind) }
    }
}
