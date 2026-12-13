import Foundation

/// T-D8：knowledge/ 下每个 JSON 文件的外层结构。
/// `deleted` 是墓碑（id → 删除时间），防止另一台设备的旧副本把已删除的条目合并回来。
struct KnowledgeEnvelope<T: KnowledgeRecord>: Codable {
    var schemaVersion: Int
    var items: [T]
    var deleted: [String: Double]

    init(items: [T] = [], deleted: [String: Double] = [:]) {
        self.schemaVersion = 1
        self.items = items
        self.deleted = deleted
    }

    enum CodingKeys: String, CodingKey { case schemaVersion, items, deleted }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        items = try c.decodeIfPresent([T].self, forKey: .items) ?? []
        deleted = try c.decodeIfPresent([String: Double].self, forKey: .deleted) ?? [:]
    }
}

/// 冲突策略（T-D8）：按 updatedAt 后写为准；内容不同的落败版本写进冲突副本。
enum KnowledgeMerge {
    struct Outcome<T: KnowledgeRecord> {
        var envelope: KnowledgeEnvelope<T>
        /// 内容不同而落败的版本（保留为冲突副本）
        var losers: [T]
    }

    static func merge<T: KnowledgeRecord>(_ a: KnowledgeEnvelope<T>, _ b: KnowledgeEnvelope<T>) -> Outcome<T> {
        var deleted = a.deleted
        for (id, t) in b.deleted { deleted[id] = max(deleted[id] ?? 0, t) }
        var winners: [String: T] = [:]
        var order: [String] = []
        var losers: [T] = []
        for item in a.items + b.items {
            if let cur = winners[item.id] {
                if cur == item { continue }
                // 同时间戳时取 a（本机）的版本，结果确定
                if item.updatedAt > cur.updatedAt {
                    winners[item.id] = item
                    losers.append(cur)
                } else {
                    losers.append(item)
                }
            } else {
                winners[item.id] = item
                order.append(item.id)
            }
        }
        var items: [T] = []
        for id in order {
            guard let item = winners[id] else { continue }
            // 删除晚于最后一次修改才算删除；删除后又在别处编辑过的条目保留
            if let del = deleted[id], del >= item.updatedAt { continue }
            items.append(item)
        }
        // 墓碑只需保留 90 天
        let horizon = nowStamp() - 90 * 86_400
        deleted = deleted.filter { $0.value > horizon }
        return Outcome(envelope: KnowledgeEnvelope(items: items, deleted: deleted), losers: losers)
    }
}

/// knowledge/ 目录的读写：原子写 + 写前与磁盘版本合并 + iCloud 冲突版本处理
struct KnowledgeFileIO {
    let dir: URL

    var topicsURL: URL { dir.appendingPathComponent("topics.json") }
    var cardsURL: URL { dir.appendingPathComponent("cards.json") }
    var relationsURL: URL { dir.appendingPathComponent("relations.json") }
    var matrixDir: URL { dir.appendingPathComponent("matrix", isDirectory: true) }
    var askDir: URL { dir.appendingPathComponent("ask", isDirectory: true) }
    var conflictsDir: URL { dir.appendingPathComponent("conflicts", isDirectory: true) }

    func matrixURL(_ topicId: String) -> URL { matrixDir.appendingPathComponent(safe(topicId) + ".json") }
    func askURL(_ id: String) -> URL { askDir.appendingPathComponent(safe(id) + ".json") }

    func bootstrap() {
        let fm = FileManager.default
        for d in [dir, matrixDir, askDir] {
            try? fm.createDirectory(at: d, withIntermediateDirectories: true)
        }
    }

    func read<T: KnowledgeRecord>(_ url: URL, as: T.Type) -> KnowledgeEnvelope<T> {
        var env = decode(url, as: T.self) ?? KnowledgeEnvelope<T>()
        // iCloud 在两台设备同时改同一文件时会留下冲突版本：逐个合并后标记已解决
        if let versions = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !versions.isEmpty {
            for v in versions {
                if let other = decode(v.url, as: T.self) {
                    let out = KnowledgeMerge.merge(env, other)
                    env = out.envelope
                    saveConflictCopy(out.losers, name: url.deletingPathExtension().lastPathComponent)
                }
                v.isResolved = true
            }
            try? NSFileVersion.removeOtherVersionsOfItem(at: url)
            try? write(env, to: url)
        }
        return env
    }

    /// 写前先读磁盘：另一台设备在此期间写入的条目不会被覆盖
    @discardableResult
    func mergeAndWrite<T: KnowledgeRecord>(_ local: KnowledgeEnvelope<T>, to url: URL) throws -> KnowledgeEnvelope<T> {
        var result = local
        if let disk = decode(url, as: T.self) {
            let out = KnowledgeMerge.merge(local, disk)
            result = out.envelope
            saveConflictCopy(out.losers, name: url.deletingPathExtension().lastPathComponent)
        }
        try write(result, to: url)
        return result
    }

    func write<T: Encodable>(_ value: T, to url: URL) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try enc.encode(value).write(to: url, options: .atomic)
    }

    func remove(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    func listIDs(in dir: URL) -> [String] {
        let items = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return items.filter { $0.pathExtension == "json" }.map { $0.deletingPathExtension().lastPathComponent }.sorted()
    }

    private func decode<T: KnowledgeRecord>(_ url: URL, as: T.Type) -> KnowledgeEnvelope<T>? {
        guard let raw = try? Data(contentsOf: url), !raw.isEmpty else { return nil }
        return try? JSONDecoder().decode(KnowledgeEnvelope<T>.self, from: raw)
    }

    private func saveConflictCopy<T: KnowledgeRecord>(_ losers: [T], name: String) {
        guard !losers.isEmpty else { return }
        let stamp = Int(nowStamp() * 1000)
        try? write(KnowledgeEnvelope(items: losers), to: conflictsDir.appendingPathComponent("\(name)-\(stamp).json"))
    }

    private func safe(_ id: String) -> String {
        id.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
    }
}
