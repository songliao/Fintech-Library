import SwiftUI

struct LibraryHomeView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.horizontalSizeClass) private var hSize
    var onOpenDetail: (String) -> Void
    var onOpenPDF: (String, Int) -> Void
    var onOpenAI: (String) -> Void
    var onImport: () -> Void
    var onAddLink: () -> Void = {}

    private var compact: Bool { hSize == .compact }
    private var documents: [Doc] { store.libraryDocuments }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    if !compact { header }
                    resultsHeader
                    documentGrid
                }
                .frame(maxWidth: Design.contentWidth, alignment: .leading)
                .padding(.horizontal, compact ? 16 : 28)
                .padding(.top, compact ? 8 : 16)
                .padding(.bottom, compact ? 88 : 32)
            }
            .scrollIndicators(.automatic)
            if store.selecting { bulkBar }
        }
        .background(Ink.bg0)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("书库")
                .font(.largeTitle.weight(.bold))
                .fontDesign(.serif)
                .foregroundStyle(Ink.ink)
            Spacer(minLength: 16)
            stats
        }
    }

    private var stats: some View {
        HStack(spacing: 20) {
            stat(value: store.data.order.count, label: "全部文献")
            stat(value: store.data.order.reduce(0) { $0 + (store.data.docs[$1]?.pages ?? 0) }, label: "总页数")
            stat(value: store.aiMeta.count, label: "AI 重排")
        }
    }

    private func stat(value: Int, label: String) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text("\(value)")
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(Ink.ink)
            Text(label)
                .font(.caption2)
                .foregroundStyle(Ink.muted)
        }
    }

    private var resultsHeader: some View {
        HStack(spacing: 8) {
            Text(store.libraryType == "all" ? "全部文献" : DocType(rawValue: store.libraryType)?.label ?? "文献")
                .font(.title3.weight(.semibold))
                .fontDesign(.serif)
                .foregroundStyle(Ink.ink)
            Text("\(documents.count)")
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(Ink.gold)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Ink.goldSoft, in: Capsule())
            Spacer()
            if !compact {
                Text(store.sort.label)
                    .font(.caption)
                    .foregroundStyle(Ink.muted)
            }
            Menu {
                Picker("体裁", selection: Binding(
                    get: { store.libraryType },
                    set: { store.selectLibraryType($0) }
                )) {
                    Text("全部体裁").tag("all")
                    ForEach(DocType.allCases) { type in
                        Label(type.label, systemImage: type.icon).tag(type.rawValue)
                    }
                }
            } label: {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Ink.ink)
                    .frame(width: Design.minTap, height: Design.minTap)
                    .glassSurface(in: Circle(), tint: Ink.bg3.opacity(0.25))
            }
            .accessibilityLabel("按体裁浏览")
        }
    }

    @ViewBuilder
    private var documentGrid: some View {
        if documents.isEmpty {
            emptyState
        } else if store.layout == "grid" {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: compact ? 270 : 252), spacing: 16)], spacing: 16) {
                ForEach(documents) { doc in
                    Button { tap(doc) } label: {
                        CardView(doc: doc, selecting: store.selecting, selected: store.selection.contains(doc.id), cached: store.aiMeta[doc.id] != nil)
                    }
                    .buttonStyle(.plain)
                    .contextMenu { cardMenu(doc) }
                    .accessibilityLabel("\(doc.title)，\(DocType(rawValue: doc.type)?.label ?? "文献")")
                }
            }
        } else {
            LazyVStack(spacing: 10) {
                ForEach(documents) { doc in
                    Button { tap(doc) } label: {
                        RowView(doc: doc, selecting: store.selecting, selected: store.selection.contains(doc.id), cached: store.aiMeta[doc.id] != nil)
                    }
                    .buttonStyle(.plain)
                    .contextMenu { cardMenu(doc) }
                    .accessibilityLabel("\(doc.title)，\(DocType(rawValue: doc.type)?.label ?? "文献")")
                }
                .onMove { from, to in
                    guard store.sort == .manual else { return }
                    store.moveFiltered(from: from, to: to, in: documents.map(\.id))
                }
            }
            .environment(\.editMode, .constant(store.sort == .manual && !store.selecting ? .active : .inactive))
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: store.data.order.isEmpty ? "books.vertical" : "tray")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(Ink.faint)
            Text(store.data.order.isEmpty ? "书房还是空的" : "这里暂时没有文献")
                .font(.title3.weight(.semibold))
                .fontDesign(.serif)
                .foregroundStyle(Ink.inkDim)
            Text(store.data.order.isEmpty ? "导入 PDF 或粘贴网页链接，开始建立你的研究书库。" : "换一个体裁筛选试试。")
                .font(.subheadline)
                .foregroundStyle(Ink.muted)
                .multilineTextAlignment(.center)
            if store.data.order.isEmpty {
                VStack(spacing: 10) {
                    Button("导入 PDF", action: onImport)
                        .appProminentAction()
                    Button("从网页链接导入", action: onAddLink)
                        .buttonStyle(.bordered)
                        .tint(Ink.gold)
                }
            } else {
                Button("显示全部文献") { store.clearLibraryFilter() }
                    .buttonStyle(CyanButtonStyle())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 64)
        .cardSurface()
    }

    private func tap(_ doc: Doc) {
        if store.selecting {
            if store.selection.contains(doc.id) { store.selection.remove(doc.id) }
            else { store.selection.insert(doc.id) }
        } else {
            onOpenDetail(doc.id)
        }
    }

    @ViewBuilder
    private func cardMenu(_ doc: Doc) -> some View {
        Button { onOpenPDF(doc.id, 1) } label: { Label("阅读 PDF", systemImage: "doc.richtext") }
        Button { onOpenAI(doc.id) } label: { Label(store.aiMeta[doc.id] != nil ? "读重排版" : "AI 重排", systemImage: "sparkles") }
        Divider()
        Button {
            store.setRead(doc.id, doc.readState != .read)
        } label: {
            Label(doc.readState == .read ? "取消已读" : "标记已读", systemImage: "checkmark.circle")
        }
        Button {
            store.update(doc.id) { $0.favorite.toggle() }
        } label: {
            Label(doc.favorite ? "取消收藏" : "收藏", systemImage: doc.favorite ? "star.slash" : "star")
        }
        Divider()
        Button(role: .destructive) { store.delete([doc.id]) } label: { Label("删除", systemImage: "trash") }
    }

    private var bulkBar: some View {
        VStack(spacing: 8) {
            HStack {
                Text("\(store.selection.count) 项已选")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Ink.ink)
                Spacer()
                Button(store.selection.count == documents.count ? "清空" : "全选") {
                    if store.selection.count == documents.count { store.selection = [] }
                    else { store.selection = Set(documents.map(\.id)) }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Ink.cyan)
                .frame(minHeight: Design.minTap)
            }
            GlassGroup(spacing: 10) {
                HStack(spacing: 10) {
                    Button("标记已读") { store.bulkSet(status: "read") }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(store.selection.isEmpty)
                    Button("收藏") { store.bulkSet(favorite: true) }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(store.selection.isEmpty)
                    Spacer()
                    Button("删除") { store.delete(Array(store.selection)) }
                        .buttonStyle(QuietButtonStyle(tint: Ink.red))
                        .disabled(store.selection.isEmpty)
                    Button("完成") { store.selecting = false; store.selection = [] }
                        .appProminentAction()
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.regularMaterial)
        .overlay(alignment: .top) { Divider() }
    }
}
