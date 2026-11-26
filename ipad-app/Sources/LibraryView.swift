import SwiftUI
import UniformTypeIdentifiers

struct DetailTarget: Identifiable, Hashable { var id: String }
struct EditTarget: Identifiable, Hashable { var id: String }

struct LibraryView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var detailTarget: DetailTarget?
    @State private var editTarget: EditTarget?
    @State private var pdfTarget: PDFTarget?
    @State private var aiTarget: AITarget?
    @State private var showSettings = false
    @State private var showImporter = false
    @State private var showSaveView = false
    @State private var viewName = ""
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var showSidebarSheet = false

    /// iPhone 等窄屏：列表优先，侧栏收进抽屉
    private var compactLayout: Bool { hSize == .compact }

    var body: some View {
        @Bindable var store = store
        Group {
            if compactLayout {
                compactRoot
            } else {
                splitRoot
            }
        }
        .sheet(item: $detailTarget) { target in
            DetailView(
                id: target.id,
                onPDF: { id, page in openPDF(id, page: page) },
                onAI: { id in openAI(id) },
                onEdit: { id in editTarget = EditTarget(id: id) }
            )
        }
        .sheet(item: $editTarget) { target in
            EditDocView(id: target.id)
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .fullScreenCover(item: $pdfTarget) { target in
            PDFReaderView(target: target)
        }
        .fullScreenCover(item: $aiTarget) { target in
            AIReaderView(id: target.id)
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.pdf],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result { store.importPDFs(urls) }
        }
        .alert("保存当前视图", isPresented: $showSaveView) {
            TextField("视图名称", text: $viewName)
            Button("保存") { store.saveView(name: viewName) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("把当前的搜索、筛选与排序保存为侧栏快捷视图。")
        }
        .overlay(alignment: .bottom) {
            ToastStack(toasts: store.toasts)
                .animation(.spring(duration: 0.35), value: store.toasts.map(\.id))
        }
    }

    /// iPad：分栏
    private var splitRoot: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView(onSaveView: {
                viewName = ""
                showSaveView = true
            })
            .navigationSplitViewColumnWidth(min: 250, ideal: 280, max: 330)
        } detail: {
            detailContent
        }
    }

    /// iPhone：单列 + 侧栏抽屉
    private var compactRoot: some View {
        NavigationStack {
            detailContent
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            showSidebarSheet = true
                        } label: {
                            Image(systemName: "sidebar.left")
                        }
                        .accessibilityLabel("侧栏")
                    }
                    toolbarContent
                }
        }
        .sheet(isPresented: $showSidebarSheet) {
            NavigationStack {
                SidebarView(onSaveView: {
                    viewName = ""
                    showSaveView = true
                    showSidebarSheet = false
                })
                .navigationTitle("文献书房")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("完成") { showSidebarSheet = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private var detailContent: some View {
        @Bindable var store = store
        return content
            .background(Ink.bg0)
            .navigationTitle("文献书房")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $store.query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "搜索标题、作者、标签、摘要"
            )
            .task { CloudSyncManager.shared.attach(store: store) }
            .toolbar { toolbarContent }
    }

    private func openPDF(_ id: String, page: Int = 1) {
        detailTarget = nil
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 380_000_000)
            pdfTarget = PDFTarget(id: id, page: page)
        }
    }

    private func openAI(_ id: String) {
        detailTarget = nil
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 380_000_000)
            aiTarget = AITarget(id: id)
        }
    }

    // MARK: - 工具栏

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Menu {
                Picker("排序", selection: Binding(
                    get: { store.sort },
                    set: { store.sort = $0; store.activeViewID = nil }
                )) {
                    ForEach(SortKey.allCases) { key in
                        Text(key.label).tag(key)
                    }
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
            }
            .accessibilityLabel("排序方式")

            Button {
                store.layout = store.layout == "grid" ? "list" : "grid"
                store.activeViewID = nil
            } label: {
                Image(systemName: store.layout == "grid" ? "list.bullet" : "square.grid.2x2")
            }
            .accessibilityLabel(store.layout == "grid" ? "切换列表视图" : "切换卡片视图")

            Button {
                store.selecting.toggle()
                if !store.selecting { store.selection = [] }
            } label: {
                Image(systemName: store.selecting ? "checkmark.circle.fill" : "checkmark.circle")
            }
            .accessibilityLabel("批量选择")

            Button {
                showImporter = true
            } label: {
                Image(systemName: "plus")
            }
            .accessibilityLabel("导入 PDF")

            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
            }
            .accessibilityLabel("设置")
        }
    }

    // MARK: - 内容

    private var content: some View {
        VStack(spacing: 0) {
            chipsBar
            Divider().overlay(Ink.line)
            if store.filtered.isEmpty {
                emptyState
            } else if store.layout == "grid" {
                grid
            } else {
                list
            }
            if store.selecting { bulkBar }
        }
    }

    private var chipsBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip(label: "全部类型", active: store.type == "all") { store.type = "all"; store.activeViewID = nil }
                    ForEach(DocType.allCases) { t in
                        chip(label: t.label, active: store.type == t.rawValue) {
                            store.type = t.rawValue; store.activeViewID = nil
                        }
                    }
                    if store.hasActiveFilter {
                        Button {
                            store.clearFilters()
                        } label: {
                            Label("清除筛选", systemImage: "xmark.circle")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(Ink.muted)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
            let docs = store.filtered
            Text("\(docs.count) 篇文献 · 共 \(docs.reduce(0) { $0 + $1.pages }) 页")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Ink.muted)
                .padding(.horizontal, 16)
        }
        .padding(.vertical, 10)
        .background(Ink.bg1)
    }

    private func chip(label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? Ink.gold : Ink.inkDim)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(active ? Ink.goldSoft : Ink.bg3, in: Capsule())
                .overlay(Capsule().strokeBorder(active ? Ink.gold.opacity(0.45) : Ink.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 265), spacing: 14)], spacing: 14) {
                ForEach(store.filtered) { doc in
                    CardView(
                        doc: doc,
                        selecting: store.selecting,
                        selected: store.selection.contains(doc.id),
                        cached: store.aiMeta[doc.id] != nil
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { tap(doc) }
                    .contextMenu { cardMenu(doc) }
                }
            }
            .padding(16)
        }
        .scrollIndicators(.visible)
    }

    private var list: some View {
        List {
            ForEach(store.filtered) { doc in
                RowView(
                    doc: doc,
                    selecting: store.selecting,
                    selected: store.selection.contains(doc.id),
                    cached: store.aiMeta[doc.id] != nil
                )
                .contentShape(Rectangle())
                .onTapGesture { tap(doc) }
                .contextMenu { cardMenu(doc) }
                .listRowBackground(Ink.bg1)
                .listRowSeparatorTint(Ink.line)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            }
            .onMove { from, to in
                guard store.sort == .manual else { return }
                store.moveFiltered(from: from, to: to, in: store.filtered.map(\.id))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Ink.bg0)
        .environment(\.editMode, .constant(store.sort == .manual && !store.selecting ? .active : .inactive))
    }

    private func tap(_ doc: Doc) {
        if store.selecting {
            if store.selection.contains(doc.id) { store.selection.remove(doc.id) }
            else { store.selection.insert(doc.id) }
        } else {
            detailTarget = DetailTarget(id: doc.id)
        }
    }

    @ViewBuilder
    private func cardMenu(_ doc: Doc) -> some View {
        Button { pdfTarget = PDFTarget(id: doc.id) } label: { Label("阅读 PDF", systemImage: "doc.richtext") }
        if store.aiMeta[doc.id] != nil {
            Button { aiTarget = AITarget(id: doc.id) } label: { Label("读重排版", systemImage: "sparkles") }
        } else {
            Button { aiTarget = AITarget(id: doc.id) } label: { Label("AI 重排", systemImage: "sparkles") }
        }
        Divider()
        Button {
            store.update(doc.id) { $0.status = $0.status == "read" ? "unread" : "read" }
        } label: {
            Label(doc.status == "read" ? "标记待读" : "标记已读", systemImage: "checkmark.circle")
        }
        Button {
            store.update(doc.id) { $0.favorite.toggle() }
        } label: {
            Label(doc.favorite ? "取消收藏" : "收藏", systemImage: doc.favorite ? "star.slash" : "star")
        }
        Divider()
        Button(role: .destructive) {
            store.delete([doc.id])
        } label: { Label("删除", systemImage: "trash") }
    }

    private var bulkBar: some View {
        HStack(spacing: 12) {
            Text("\(store.selection.count) 项已选")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Ink.ink)
            Button(store.selection.count == store.filtered.count ? "清空" : "全选") {
                if store.selection.count == store.filtered.count { store.selection = [] }
                else { store.selection = Set(store.filtered.map(\.id)) }
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Ink.cyan)
            Spacer()
            Button("标记已读") { store.bulkSet(status: "read") }
                .buttonStyle(QuietButtonStyle())
                .disabled(store.selection.isEmpty)
            Button("收藏") { store.bulkSet(favorite: true) }
                .buttonStyle(QuietButtonStyle())
                .disabled(store.selection.isEmpty)
            Button("删除") { store.delete(Array(store.selection)) }
                .buttonStyle(QuietButtonStyle(tint: Ink.red))
                .disabled(store.selection.isEmpty)
            Button("完成") { store.selecting = false; store.selection = [] }
                .buttonStyle(GoldButtonStyle())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Ink.bg2)
        .overlay(alignment: .top) { Rectangle().fill(Ink.line).frame(height: 1) }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "books.vertical")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(Ink.faint)
            Text(store.data.order.isEmpty ? "书房还是空的" : "没有匹配的文献")
                .font(Serif.font(19, weight: .semibold))
                .foregroundStyle(Ink.inkDim)
            Text(store.data.order.isEmpty ? "点右上角 + 导入 PDF 开始建库。" : "换个关键词，或清除当前筛选条件。")
                .font(.system(size: 13))
                .foregroundStyle(Ink.muted)
            if store.hasActiveFilter {
                Button("清除筛选") { store.clearFilters() }
                    .buttonStyle(CyanButtonStyle())
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}