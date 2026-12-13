import Foundation

/// T-D1 / T-D2 / T-D9：旧库（schemaVersion nil/1）升级到 V3（schemaVersion 2）。
/// 纯函数，便于单元测试；文件备份由 LibraryStore 在写入前完成。
enum KnowledgeMigration {
    static let currentSchema = 2
    static let paletteCount = 5

    struct Result {
        var data: LibraryData
        var topics: [Topic]
        var changed: Bool
    }

    /// - Parameters:
    ///   - data: library.json 解码结果
    ///   - existing: knowledge/topics.json 中已有的主题（另一台设备可能已迁移过）
    static func migrate(_ data: LibraryData, existing: [Topic], now: Double = nowStamp()) -> Result {
        var data = data
        var topics = existing.sorted { $0.order < $1.order }
        var byName: [String: Topic] = [:]
        for t in topics { byName[normalized(t.name)] = t }
        var changed = false

        func ensureTopic(_ rawName: String) -> String? {
            let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            if let t = byName[normalized(name)] { return t.id }
            let order = (topics.map(\.order).max() ?? -1) + 1
            let t = Topic(id: Topic.stableID(for: name), name: name, colorIndex: topics.count % paletteCount,
                          order: order, createdAt: now,
                          // 已是新库却缺主题实体（多半是 topics.json 还没从 iCloud 下载）：时间记 0，真正的实体到了以它为准
                          updatedAt: data.schemaVersion == currentSchema ? 0 : now)
            topics.append(t)
            byName[normalized(name)] = t
            changed = true
            return t.id
        }

        // 按书库显示顺序遍历，保证主题颜色分配稳定；不在 order 里的文献按 id 排序补上
        let ids = data.order + data.docs.keys.filter { !data.order.contains($0) }.sorted()
        for id in ids {
            guard var doc = data.docs[id] else { continue }
            let before = doc
            if doc.topicIds == nil {
                var seen = Set<String>()
                doc.topicIds = doc.topics.compactMap(ensureTopic).filter { seen.insert($0).inserted }
            } else {
                // 已迁移的文献：仍确保旧字段里出现的新主题有实体（旧版 App 回滚期间可能写入过）
                for name in doc.topics { _ = ensureTopic(name) }
                let known = Set(topics.map(\.id))
                let fromNames = doc.topics.compactMap { byName[normalized($0)]?.id }
                var merged = doc.topicIds!.filter { known.contains($0) }
                for tid in fromNames where !merged.contains(tid) { merged.append(tid) }
                doc.topicIds = merged
            }
            if doc.triage == nil {
                // 旧库里已有主题的文献视为已整理；没有主题的进入待整理
                doc.triage = Triage(status: (doc.topicIds ?? []).isEmpty ? .pending : .accepted)
            }
            if doc != before {
                data.docs[id] = doc
                changed = true
            }
        }
        if data.schemaVersion != currentSchema {
            data.schemaVersion = currentSchema
            changed = true
        }
        return Result(data: data, topics: topics, changed: changed)
    }

    static func needsBackup(_ data: LibraryData) -> Bool {
        (data.schemaVersion ?? 1) < currentSchema
    }

    static func normalized(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
