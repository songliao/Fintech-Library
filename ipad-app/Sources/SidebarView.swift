import SwiftUI

struct SidebarView: View {
    @Environment(LibraryStore.self) private var store
    var onSaveView: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                brand
                statusSection
                topicSection
                viewsSection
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
                Text("Fintech Library")
                    .font(Serif.font(17, weight: .bold))
                    .foregroundStyle(Ink.ink)
                Text("文献书房 · 本地优先")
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
            navRow(key: "all", label: "全部文献", icon: "square.grid.2x2", color: Ink.muted, count: store.count(status: "all"), active: store.status == "all" && store.activeViewID == nil) {
                store.status = "all"; store.activeViewID = nil
            }
            ForEach(ReadStatus.allCases) { s in
                navRow(key: s.rawValue, label: s.label, icon: icon(s), color: s.color, count: store.count(status: s.rawValue), active: store.status == s.rawValue && store.activeViewID == nil) {
                    store.status = s.rawValue; store.activeViewID = nil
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

    private var topicSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("研究主题")
            ForEach(TopicMeta.all, id: \.key) { t in
                Button {
                    store.topic = store.topic == t.key ? "all" : t.key
                    store.activeViewID = nil
                } label: {
                    HStack(spacing: 9) {
                        Circle().fill(t.color).frame(width: 8, height: 8)
                        Text(t.name)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(store.topic == t.key ? Ink.ink : Ink.inkDim)
                            .lineLimit(1)
                        Spacer()
                        Text("\(store.count(topic: t.key))")
                            .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(Ink.faint)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(store.topic == t.key ? t.color.opacity(0.1) : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(store.topic == t.key ? t.color.opacity(0.35) : Color.clear, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var viewsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("保存的视图")
            if store.views.isEmpty {
                Text("筛选到满意的状态后，可保存为快捷视图。")
                    .font(.system(size: 12))
                    .foregroundStyle(Ink.faint)
                    .padding(.horizontal, 10)
            }
            ForEach(store.views) { v in
                HStack(spacing: 8) {
                    Button {
                        store.applyView(v)
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: "bookmark.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(store.activeViewID == v.id ? Ink.gold : Ink.faint)
                            Text(v.name)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(store.activeViewID == v.id ? Ink.gold : Ink.inkDim)
                                .lineLimit(1)
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)
                    Button {
                        store.deleteView(v)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Ink.faint)
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("删除视图 \(v.name)")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(store.activeViewID == v.id ? Ink.goldSoft : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            Button(action: onSaveView) {
                Label("保存当前视图", systemImage: "plus")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Ink.cyan)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Ink.cyan.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Ink.cyan.opacity(0.25), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
        }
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
            Text("数据保存在本机 · AI 仅连接 DeepSeek 官方接口")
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