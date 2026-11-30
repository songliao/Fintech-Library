import SwiftUI

struct BrowseView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.horizontalSizeClass) private var hSize
    var onOpenDetail: (String) -> Void
    var onOpenPDF: (String, Int) -> Void
    var onOpenAI: (String) -> Void

    @State private var showAllTags = false

    private var compact: Bool { hSize == .compact }
    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: compact ? 148 : 184), spacing: 12)]
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    header
                    if store.hasBrowseFilter { selectionTrail(proxy: proxy) }
                    genreSection
                    topicSection
                    tagSection
                    resultsHeader
                    resultsGrid
                }
                .frame(maxWidth: Design.contentWidth, alignment: .leading)
                .padding(.horizontal, compact ? 16 : 28)
                .padding(.top, compact ? 8 : 16)
                .padding(.bottom, 36)
            }
            .scrollIndicators(.automatic)
            .background(Ink.bg0)
            // 从文献详情页点标签 / 主题跳转过来时，直接把筛选结果带到眼前
            .task(id: store.browseResultFocus) {
                guard store.hasBrowseFilter else { return }
                try? await Task.sleep(nanoseconds: 220_000_000)
                withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo("browse-results", anchor: .top) }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("EXPLORE THE LIBRARY")
                .font(.caption.weight(.bold).smallCaps())
                .tracking(2.2)
                .foregroundStyle(Ink.cyan)
            Text("沿着研究路径阅读")
                .font(compact ? .title.weight(.bold) : .largeTitle.weight(.bold))
                .fontDesign(.serif)
                .foregroundStyle(Ink.ink)
        }
    }

    private func selectionTrail(proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .font(.caption)
                .foregroundStyle(Ink.gold)
            if store.browseType != "all" {
                trailChip(DocType(rawValue: store.browseType)?.label ?? store.browseType) { store.selectBrowseType("all") }
            }
            if store.browseTopic != "all" {
                trailChip(store.browseTopic) { store.selectBrowseTopic("all") }
            }
            if store.browseTag != "all" {
                trailChip("# \(store.browseTag)") { store.browseTag = "all" }
            }
            Spacer()
            Button("查看结果") {
                withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo("browse-results", anchor: .top) }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Ink.cyan)
            .frame(minHeight: Design.minTap)
        }
    }

    private func trailChip(_ title: String, clear: @escaping () -> Void) -> some View {
        Button(action: clear) {
            HStack(spacing: 4) {
                Text(title).lineLimit(1)
                Image(systemName: "xmark").font(.caption)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Ink.gold)
            .padding(.horizontal, 12)
            .frame(minHeight: Design.minTap)
            .glassSurface(in: Capsule(), tint: Ink.gold.opacity(0.12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("清除筛选 \(title)")
    }

    private var genreSection: some View {
        filterSection(
            title: "体裁",
            subtitle: "文献的呈现方式",
            items: store.browseTypes,
            select: store.selectBrowseType,
            keyLabel: { DocType(rawValue: $0)?.label ?? $0 }
        ) { item in
            FilterCard(title: DocType(rawValue: item.key)?.label ?? item.key,
                       detail: "文献体裁",
                       count: item.count,
                       selected: store.browseType == item.key,
                       color: Ink.gold) {
                Image(systemName: DocType(rawValue: item.key)?.icon ?? "doc.text")
            }
        } allCard: {
            FilterCard(title: "全部体裁", detail: "不限呈现方式", count: store.data.order.count,
                       selected: store.browseType == "all", color: Ink.gold) {
                Image(systemName: "square.grid.2x2")
            }
        }
    }

    private var topicSection: some View {
        filterSection(
            title: "研究主题",
            subtitle: "聚焦核心问题与方法",
            items: store.browseTopics,
            select: store.selectBrowseTopic
        ) { item in
            FilterCard(title: item.key, detail: "研究主题", count: item.count,
                       selected: store.browseTopic == item.key, color: TopicMeta.color(item.key)) {
                Image(systemName: "circle.hexagongrid")
            }
        } allCard: {
            FilterCard(title: "全部主题", detail: "不限研究方向", count: store.typeDocumentCount,
                       selected: store.browseTopic == "all", color: Ink.cyan) {
                Image(systemName: "circle.hexagongrid.fill")
            }
        }
    }

    private var tagSection: some View {
        filterSection(
            title: "标签",
            subtitle: "用关键词继续缩小范围",
            items: store.browseTags,
            select: store.selectBrowseTag,
            visibleLimit: showAllTags ? nil : (compact ? 8 : 12)
        ) { item in
            FilterCard(title: item.key, detail: "关键词标签", count: item.count,
                       selected: store.browseTag == item.key, color: TopicMeta.color(item.key)) {
                Image(systemName: "number")
            }
        } allCard: {
            FilterCard(title: "全部标签", detail: "不限关键词", count: store.browseTopicDocumentCount,
                       selected: store.browseTag == "all", color: Ink.cyan) {
                Image(systemName: "number.circle")
            }
        }
    }

    private func filterSection<Card: View>(
        title: String,
        subtitle: String,
        items: [(key: String, count: Int)],
        select: @escaping (String) -> Void,
        visibleLimit: Int? = nil,
        keyLabel: @escaping (String) -> String = { $0 },
        @ViewBuilder card: @escaping ([(key: String, count: Int)].Element) -> Card,
        @ViewBuilder allCard: @escaping () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.title3.weight(.semibold))
                        .fontDesign(.serif)
                        .foregroundStyle(Ink.ink)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(Ink.muted)
                }
                Spacer()
                Text("\(items.count) 项")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Ink.faint)
            }
            if items.isEmpty {
                emptyFilterHint(title)
            }
            LazyVGrid(columns: columns, spacing: 12) {
                Button { select("all") } label: {
                    allCard()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(title) 全部")
                ForEach(Array(items.prefix(visibleLimit ?? items.count).enumerated()), id: \.element.key) { _, item in
                    Button { select(item.key) } label: {
                        card(item)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(title) \(keyLabel(item.key))，\(item.count) 篇")
                }
            }
            if let visibleLimit, items.count > visibleLimit {
                Button {
                    showAllTags.toggle()
                } label: {
                    Label(showAllTags ? "收起标签" : "展开全部 \(items.count) 个标签", systemImage: showAllTags ? "chevron.up" : "chevron.down")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Ink.cyan)
                        .frame(maxWidth: .infinity, minHeight: Design.minTap)
                        .glassSurface(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .id("filter-\(title)")
    }

    private func emptyFilterHint(_ title: String) -> some View {
        Text(title == "研究主题" ? "当前体裁下暂无主题。导入文献后可由 AI 自动识别。" : "当前范围内暂无标签，可先在文献详情中添加。")
            .font(.caption)
            .foregroundStyle(Ink.faint)
            .padding(.vertical, 4)
    }

    private var resultsHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            HStack(alignment: .firstTextBaseline) {
                Text("筛选结果")
                    .font(.title2.weight(.semibold))
                    .fontDesign(.serif)
                    .foregroundStyle(Ink.ink)
                Text("\(store.browseDocuments.count) 篇")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(Ink.gold)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Ink.goldSoft, in: Capsule())
                Spacer()
                if store.hasBrowseFilter {
                    Button("清除筛选") { store.clearBrowseFilters() }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Ink.cyan)
                        .frame(minHeight: Design.minTap)
                }
            }
        }
        .id("browse-results")
    }

    @ViewBuilder
    private var resultsGrid: some View {
        if store.browseDocuments.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "tray")
                    .font(.largeTitle.weight(.light))
                    .foregroundStyle(Ink.faint)
                Text("没有同时符合这些条件的文献")
                    .font(.headline)
                    .foregroundStyle(Ink.inkDim)
                Button("清除筛选，重新浏览") { store.clearBrowseFilters() }
                    .buttonStyle(CyanButtonStyle())
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 48)
            .cardSurface()
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: compact ? 270 : 252), spacing: 16)], spacing: 16) {
                ForEach(store.browseDocuments) { doc in
                    Button { onOpenDetail(doc.id) } label: {
                        CardView(doc: doc, selecting: false, selected: false, cached: store.aiMeta[doc.id] != nil)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button { onOpenPDF(doc.id, 1) } label: { Label("阅读 PDF", systemImage: "doc.richtext") }
                        Button { onOpenAI(doc.id) } label: { Label("AI 阅读", systemImage: "sparkles") }
                    }
                    .accessibilityLabel("\(doc.title)，\(DocType(rawValue: doc.type)?.label ?? "文献")")
                }
            }
        }
    }
}

private struct FilterCard: View {
    let title: String
    let detail: String
    let count: Int
    let selected: Bool
    let color: Color
    let icon: () -> Image

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            icon()
                .font(.body.weight(.medium))
                .foregroundStyle(selected ? color : Ink.muted)
                .frame(width: 30, height: 30)
                .background(color.opacity(selected ? 0.14 : 0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(selected ? Ink.ink : Ink.inkDim)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Ink.faint)
                    .lineLimit(1)
            }
            Spacer(minLength: 2)
            VStack(spacing: 7) {
                Text("\(count)")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(selected ? color : Ink.faint)
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(color)
                        .accessibilityLabel("已选择")
                }
            }
            .frame(minWidth: 28, alignment: .trailing)
        }
        .padding(13)
        .frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
        .background(
            selected ? color.opacity(0.12) : Ink.bg1,
            in: RoundedRectangle(cornerRadius: 15, style: .continuous)
        )
        .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .sensoryFeedback(.selection, trigger: selected)
    }
}

private extension LibraryStore {
    var typeDocumentCount: Int {
        browseType == "all" ? data.order.count : data.order.filter { data.docs[$0]?.type == browseType }.count
    }
    var browseTopicDocumentCount: Int {
        data.order.filter { id in
            guard let doc = data.docs[id] else { return false }
            return (browseType == "all" || doc.type == browseType)
                && (browseTopic == "all" || doc.topics.contains(browseTopic))
        }.count
    }
}
