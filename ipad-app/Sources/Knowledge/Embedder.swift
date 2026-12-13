import Foundation
import NaturalLanguage

/// D-2 / T-A10：本机语境嵌入（NLContextualEmbedding，均值池化 + L2 归一化）。
/// 中文段落用简体中文模型，其余用英文（拉丁文字）模型；向量只和同一模型的向量比较。
/// 模型资源由系统按需下载；不可用时返回 nil，检索自动退化为只用全文索引。
final class Embedder: @unchecked Sendable {
    static let shared = Embedder()

    enum Model: String, CaseIterable {
        case latin, cjk
        var language: NLLanguage { self == .cjk ? .simplifiedChinese : .english }
    }

    private var models: [Model: NLContextualEmbedding] = [:]
    private var requested: Set<Model> = []
    /// 加载失败（如模拟器沙盒限制）的模型：本次运行不再重试
    private var failed: Set<Model> = []
    private let lock = NSLock()

    static func model(for text: String) -> Model {
        let scalars = text.unicodeScalars.prefix(400)
        let cjk = scalars.filter { $0.properties.isIdeographic }.count
        return Double(cjk) / Double(max(1, scalars.count)) > 0.2 ? .cjk : .latin
    }

    /// 返回已加载的模型；资源未下载时触发一次后台下载并返回 nil
    private func embedding(_ m: Model) -> NLContextualEmbedding? {
        lock.lock(); defer { lock.unlock() }
        if let e = models[m] { return e }
        if failed.contains(m) { return nil }
        guard let e = NLContextualEmbedding(language: m.language) else { failed.insert(m); return nil }
        if e.hasAvailableAssets {
            do {
                try e.load()
                models[m] = e
                return e
            } catch {
                failed.insert(m)
                return nil
            }
        }
        if !requested.contains(m) {
            requested.insert(m)
            e.requestAssets { _, _ in }
        }
        return nil
    }

    func isAvailable(_ m: Model) -> Bool { embedding(m) != nil }

    func vector(_ text: String, model m: Model? = nil) -> (model: Model, vector: [Float])? {
        let m = m ?? Self.model(for: text)
        guard let e = embedding(m) else { return nil }
        let t = String(text.prefix(1200))
        guard !t.isEmpty, let result = try? e.embeddingResult(for: t, language: m.language) else { return nil }
        var sum = [Double](repeating: 0, count: e.dimension)
        var n = 0
        result.enumerateTokenVectors(in: t.startIndex..<t.endIndex) { v, _ in
            for i in 0..<min(v.count, sum.count) { sum[i] += v[i] }
            n += 1
            return true
        }
        guard n > 0 else { return nil }
        let norm = sqrt(sum.reduce(0) { $0 + $1 * $1 })
        guard norm > 0 else { return nil }
        return (m, sum.map { Float($0 / norm) })
    }

    static func cosine(_ a: [Float], _ b: [Float]) -> Float {
        var s: Float = 0
        for i in 0..<min(a.count, b.count) { s += a[i] * b[i] }
        return s
    }

    static func encode(_ v: [Float]) -> Data { v.withUnsafeBufferPointer { Data(buffer: $0) } }

    static func decode(_ d: Data) -> [Float] {
        d.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    /// 倒数排名融合（RRF）：把全文与向量两路排名合成一路
    static func fuse(_ lists: [[Int64]], k: Double = 60) -> [Int64] {
        var score: [Int64: Double] = [:]
        for list in lists {
            for (rank, id) in list.enumerated() { score[id, default: 0] += 1 / (k + Double(rank + 1)) }
        }
        return score.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map(\.key)
    }
}
