import SwiftUI

struct SidebarView: View {
    @Environment(LibraryStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                brand
                statusSection
                typeSection
                topicSection
                tagSection
                statsSection
                footer
            }
            .padding(16)
        }
        .background(Ink.bg1)
        .scrollIndicators(.visible)
    }

    private var brand: some View {
        HStack(spacing: 11) {
            Image(systemName: "books.vertical.fill")
                .font(.system(size: 21))
                .foregroundStyle(Ink.gold)
                .frame(width: 40, height: 40)
                .background(Ink.goldSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Ink.gold.opacity(0.3), lineWidth: 1))
            VStack(alignment: .leading, spacing: 2) {
                Text("Scholar Hacker")
                    .font(Serif.font(17, weight: .bold))
                    .foregroundStyle(Ink.ink)
                Text("学术骇客 · 本地优先")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Ink.muted)
            }
        }
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t)
            .font(.system(size: 11, weight: .semibold))
            .tracking(1.6)
            .foregroundStyle(Ink.faint)
    }

    private var statusSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("阅读状态")
            navRow(key: "all", label: "全部文献", icon: "square.grid.2x2", color: Ink.muted, count: store.count(status: "all"), active: store.status == "all") {
                store.status = "all"
            }
            ForEach(ReadStatus.allCases) { s in
                navRow(key: s.rawValue, label: s.label, icon: icon(s), color: s.color, count: store.count(status: s.rawValue), active: store.status == s.rawValue) {
                    store.status = s.rawValue
                }
            }
        }
    }

    private func icon(_ s: ReadStatus) -> String {
        switch s {
        case .unread: return "circle"
        case .reading: return "book"
        case .read: return "checkmark.circle"
        }
    }

    private var typeSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("体例")
            ForEach(DocType.allCases) { t in
                navRow(key: t.rawValue, label: t.label, icon: t.icon, color: Ink.gold,
                       count: store.count(type: t.rawValue), active: store.type == t.rawValue) {
                    store.type = store.type == t.rawValue ? "all" : t.rawValue
                }
            }
        }
    }

    private var topicSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("研究主题")
            if store.allTopics.isEmpty {
                emptyHint("导入文献并由 AI 识别后，主题会自动出现在这里。")
            }
            ForEach(store.allTopics, id: \.key) { t in
                filterRow(label: t.key, color: TopicMeta.color(t.key), count: t.count,
                          active: store.topic == t.key, isOn: { store.topic = store.topic == t.key ? "all" : t.key })
            }
        }
    }

    private var tagSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("标签")
            if store.allTags.isEmpty {
                emptyHint("文献的关键词标签会自动聚合在这里。")
            }
            ForEach(store.allTags, id: \.key) { t in
                filterRow(label: t.key, color: TopicMeta.color(t.key), count: t.count,
                          active: store.tag == t.key, isOn: { store.tag = store.tag == t.key ? "all" : t.key })
            }
        }
    }

    private func emptyHint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Ink.faint)
            .padding(.horizontal, 10)
    }

    private func filterRow(label: String, color: Color, count: Int, active: Bool, isOn: @escaping () -> Void) -> some View {
        Button(action: isOn) {
            HStack(spacing: 9) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(label)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(active ? Ink.ink : Ink.inkDim)
                    .lineLimit(1)
                Spacer()
                Text("\(count)")
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(Ink.faint)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(active ? color.opacity(0.1) : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(active ? color.opacity(0.35) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var statsSection: some View {
        let entries = ReadStatus.allCases.map { ($0.label, store.count(status: $0.rawValue), $0.color) }
        let total = max(1, store.data.order.count)
        return VStack(alignment: .leading, spacing: 10) {
            sectionTitle("阅读进度")
            HStack(spacing: 16) {
                ZStack {
                    Canvas { ctx, size in
                        let c = CGPoint(x: size.width / 2, y: size.height / 2)
                        let r = min(size.width, size.height) / 2 - 8
                        var base = Path()
                        base.addArc(center: c, radius: r, startAngle: .degrees(0), endAngle: .degrees(360), clockwise: false)
                        ctx.stroke(base, with: .color(Ink.line), style: StrokeStyle(lineWidth: 13))
                        var start = -Double.pi / 2
                        for (_, count, color) in entries where count > 0 {
                            let sweep = Double(count) / Double(total) * 2 * .pi
                            var p = Path()
                            p.addArc(center: c, radius: r, startAngle: .radians(start), endAngle: .radians(start + sweep - 0.02), clockwise: false)
                            ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 13, lineCap: .round))
                            start += sweep
                        }
                    }
                    .frame(width: 104, height: 104)
                    VStack(spacing: 1) {
                        Text("\(store.data.order.count)")
                            .font(.system(size: 22, weight: .bold, design: .serif))
                            .foregroundStyle(Ink.ink)
                        Text("篇")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Ink.muted)
                    }
                }
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(entries, id: \.0) { label, count, color in
                        HStack(spacing: 7) {
                            Circle().fill(color).frame(width: 7, height: 7)
                            Text(label)
                                .font(.system(size: 12))
                                .foregroundStyle(Ink.inkDim)
                            Spacer()
                            Text("\(count)")
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .foregroundStyle(Ink.ink)
                        }
                    }
                }
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            Divider().overlay(Ink.line)
            Text("共 \(store.data.order.reduce(0) { $0 + (store.data.docs[$1]?.pages ?? 0) }) 页 · \(fmtBytes(store.totalBytes))")
                .font(.system(size: 11.5).monospacedDigit())
                .foregroundStyle(Ink.faint)
            Text("iCloud Drive 同步 · AI 连接官方接口")
                .font(.system(size: 10.5))
                .foregroundStyle(Ink.faint)
        }
        .padding(.top, 2)
    }

    private func navRow(key: String, label: String, icon: String, color: Color, count: Int, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 12.5))
                    .foregroundStyle(active ? color : Ink.faint)
                    .frame(width: 16)
                Text(label)
                    .font(.system(size: 13.5, weight: active ? .semibold : .medium))
                    .foregroundStyle(active ? Ink.ink : Ink.inkDim)
                Spacer()
                Text("\(count)")
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(active ? color : Ink.faint)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(active ? Ink.bg3 : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(active ? Ink.lineStrong : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}