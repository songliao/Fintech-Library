import Foundation

#if DEBUG
/// 仅 DEBUG + UI 测试：FLIB_AI_FAKE=1 时用固定回复代替网络调用，验证 M4 流程（矩阵、综述、问书库流式与引用）。
/// FLIB_AI_FAKE=fail 时所有调用失败，用于验证失败态；=slow 时一直不返回，用于验证生成中状态。
enum FakeAI {
    static var mode: String? { ProcessInfo.processInfo.environment["FLIB_AI_FAKE"] }
    static var enabled: Bool { mode != nil }

    struct Timeout: LocalizedError { var errorDescription: String? { "网络连接超时" } }

    /// 按模式失败或挂起
    private static func gate() async throws {
        if mode == "fail" { throw Timeout() }
        if mode == "slow" { try await Task.sleep(nanoseconds: 600_000_000_000) }
    }

    static func json(system: String, user: String) async throws -> String {
        try await Task.sleep(nanoseconds: 300_000_000)
        try await gate()
        if system.contains("comparison matrix") {
            let keys = user.components(separatedBy: "Dimensions: ").last?.components(separatedBy: "\n").first?
                .components(separatedBy: "; ").compactMap { $0.components(separatedBy: "=").first } ?? []
            let cells = keys.map { "{\"key\":\"\($0)\",\"value\":\"示例抽取：\($0)\",\"page\":2}" }
            return "{\"cells\":[\(cells.joined(separator: ","))]}"
        }
        if system.contains("cross-paper synthesis") { return "{\"synthesis\":\"两篇文献都依据原文给出结论 [示例]。\"}" }
        if system.contains("Compare papers on one dimension") { return "{\"compare\":\"示例：两篇方法不同。\"}" }
        if system.contains("search terms") { return "{\"terms\":[\"learning\",\"covariance\"]}" }
        if system.contains("follow-up questions") { return "{\"followUps\":[\"追问一\",\"追问二\",\"追问三\"],\"evidence\":{}}" }
        if system.contains("comparison dimension") { return "{\"dimension\":\"样本区间\"}" }
        if system.contains("knowledge card") { return "{\"gloss\":\"示例解读\",\"tag\":\"示例\"}" }
        throw AIError.empty
    }

    static func stream(user: String, onDelta: @escaping @MainActor (String) -> Void) async throws -> String {
        try await gate()
        if user.contains("NOEVIDENCE") {
            await onDelta("NO_EVIDENCE")
            return "NO_EVIDENCE"
        }
        let full = "第一句结论来自原文[1]。第二句结论也有依据[2]。"
        var out = ""
        for ch in full {
            out.append(ch)
            await onDelta(out)
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        return out
    }
}
#endif
