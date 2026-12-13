import Foundation

/// T-D8：knowledge/ 下每个 JSON 文件的外层结构。
/// `deleted` 是墓碑（id → 删除时间），防止另一台设备的旧副本把已删除的条目合并回来。
struct KnowledgeEnvelope<T: KnowledgeRecord>: Codable {
    var schemaVersion: Int
    var items: [T]
    var deleted: [String: Double]
    /// 解不出来的条目数（例如较新版本写入的类型）。不参与编码；大于 0 时写盘前先备份原文件
    var unreadable = 0

    init(items: [T] = [], deleted: [String: Double] = [:]) {
        self.schemaVersion = 1
        self.items = items
        self.deleted = deleted
    }

    enum CodingKeys: String, CodingKey { case schemaVersion, items, deleted }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        // 逐条解码：一条坏数据不应让整个文件读成空，更不能随后被空内容覆盖
        let list = try c.decodeIfPresent([Lossy<T>].self, forKey: .items) ?? []
        items = list.compactMap(\.value)
        unreadable = list.count - items.count
        deleted = try c.decodeIfPresent([String: Double].self, forKey: .deleted) ?? [:]
    }
}

struct Lossy<T: Decodable>: Decodable {
    var value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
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
    /// 本进程读到或写出过的版本：磁盘上的同一版本只是「旧值」，不算冲突
    private let seen = SeenVersions()

    init(dir: URL) { self.dir = dir }

    enum Failure: Error { case notDownloaded }

    /// iCloud 上有、但本机还没下载的文件
    static func isPlaceholder(_ url: URL) -> Bool {
        let fm = FileManager.default
        let stub = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).icloud")
        if fm.fileExists(atPath: stub.path) { return true }
        guard fm.isUbiquitousItem(at: url),
              let v = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]) else { return false }
        return v.ubiquitousItemDownloadingStatus == .notDownloaded
    }

    /// 请求下载还没落地的文件；返回仍在等待的数量
    @discardableResult
    func requestDownloads() -> Int {
        let fm = FileManager.default
        var waiting = 0
        for d in [dir, matrixDir, askDir] {
            for item in (try? fm.contentsOfDirectory(at: d, includingPropertiesForKeys: nil, options: [])) ?? [] {
                var url = item
                if item.lastPathComponent.hasPrefix("."), item.pathExtension == "icloud" {
                    url = d.appendingPathComponent(String(item.deletingPathExtension().lastPathComponent.dropFirst()))
                }
                guard url.pathExtension == "json", Self.isPlaceholder(url) else { continue }
                try? fm.startDownloadingUbiquitousItem(at: url)
                waiting += 1
            }
        }
        return waiting
    }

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
        seen.record(url, env.items)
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
        // 云端文件还没下载时不能写：写下去会把另一台设备的内容整份覆盖掉
        if Self.isPlaceholder(url) {
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            throw Failure.notDownloaded
        }
        var result = local
        let name = url.deletingPathExtension().lastPathComponent
        if let disk = decode(url, as: T.self) {
            if disk.unreadable > 0 { backupRaw(url, name: name) }
            let out = KnowledgeMerge.merge(local, disk)
            result = out.envelope
            saveConflictCopy(seen.unseen(url, out.losers), name: name)
        } else {
            backupRaw(url, name: name)
        }
        try write(result, to: url)
        seen.record(url, result.items)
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

    /// 整份读不出来、或含有读不出来的条目：覆盖前把原文件按内容去重备份
    private func backupRaw(_ url: URL, name: String) {
        guard let raw = try? Data(contentsOf: url), !raw.isEmpty else { return }
        let target = conflictsDir.appendingPathComponent("\(name)-unreadable-\(AtlasLayout.stableHash(String(decoding: raw, as: UTF8.self))).json")
        guard !FileManager.default.fileExists(atPath: target.path) else { return }
        try? FileManager.default.createDirectory(at: conflictsDir, withIntermediateDirectories: true)
        try? raw.write(to: target, options: .atomic)
    }

    /// 与本机镜像目录双向合并（iCloud 开关前后都能看到全部知识层数据）；只取较新者，不产生冲突副本
    func sync(with other: KnowledgeFileIO) {
        func both<T: KnowledgeRecord>(_ a: URL, _ b: URL, _ type: T.Type) {
            guard !Self.isPlaceholder(a), !Self.isPlaceholder(b) else { return }
            let x = decode(a, as: T.self), y = other.decode(b, as: T.self)
            guard x != nil || y != nil else { return }
            let merged = KnowledgeMerge.merge(x ?? KnowledgeEnvelope<T>(), y ?? KnowledgeEnvelope<T>()).envelope
            if x == nil || x!.items != merged.items || x!.deleted != merged.deleted { try? write(merged, to: a) }
            if y == nil || y!.items != merged.items || y!.deleted != merged.deleted { try? write(merged, to: b) }
        }
        both(topicsURL, other.topicsURL, Topic.self)
        both(cardsURL, other.cardsURL, KnowledgeCard.self)
        both(relationsURL, other.relationsURL, Relation.self)
        for id in Set(listIDs(in: matrixDir) + other.listIDs(in: other.matrixDir)) { both(matrixURL(id), other.matrixURL(id), MatrixSheet.self) }
        for id in Set(listIDs(in: askDir) + other.listIDs(in: other.askDir)) { both(askURL(id), other.askURL(id), AskSession.self) }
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

/// 记录每个文件里本进程见过的条目版本（id → updatedAt）
final class SeenVersions: @unchecked Sendable {
    private let lock = NSLock()
    private var map: [String: [String: Double]] = [:]

    func record<T: KnowledgeRecord>(_ url: URL, _ items: [T]) {
        lock.lock(); defer { lock.unlock() }
        map[url.path] = Dictionary(items.map { ($0.id, $0.updatedAt) }, uniquingKeysWith: max)
    }

    /// 落败版本里真正来自别处的（不是本进程自己之前的版本）
    func unseen<T: KnowledgeRecord>(_ url: URL, _ losers: [T]) -> [T] {
        lock.lock(); defer { lock.unlock() }
        let known = map[url.path] ?? [:]
        return losers.filter { known[$0.id] != $0.updatedAt }
    }
}
