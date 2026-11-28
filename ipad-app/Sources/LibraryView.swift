import SwiftUI
import UniformTypeIdentifiers

struct DetailTarget: Identifiable, Hashable { var id: String }
struct EditTarget: Identifiable, Hashable { var id: String }

private enum AppSection: String, CaseIterable, Identifiable {
    case library, browse, search, settings
    var id: String { rawValue }
    var title: String {
        switch self {
        case .library: return "书库"
        case .browse: return "浏览"
        case .search: return "搜索"
        case .settings: return "设置"
        }
    }
    var icon: String {
        switch self {
        case .library: return "books.vertical.fill"
        case .browse: return "rectangle.grid.2x2"
        case .search: return "magnifyingglass"
        case .settings: return "gearshape"
        }
    }
}

struct LibraryView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var section: AppSection = .library
    @State private var detailTarget: DetailTarget?
    @State private var editTarget: EditTarget?
    @State private var pdfTarget: PDFTarget?
    @State private var aiTarget: AITarget?
    @State private var showImporter = false

    var body: some View {
        @Bindable var store = store
        root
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
    }

    @ViewBuilder
    private var root: some View {
        if hSize == .regular {
            iPadRoot
        } else {
            phoneRoot
        }
    }

    private var phoneRoot: some View {
        TabView {
            libraryTab.tabItem { Label("书库", systemImage: "books.vertical.fill") }
            browseTab.tabItem { Label("浏览", systemImage: "rectangle.grid.2x2") }
            searchTab.tabItem { Label("搜索", systemImage: "magnifyingglass") }
            settingsTab.tabItem { Label("设置", systemImage: "gearshape") }
        }
        .tint(Ink.gold)
    }

    private var iPadRoot: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 220, ideal: Design.sidebarWidth, max: 290)
                .background(Ink.bg1)
        } detail: {
            detail
        }
        .navigationSplitViewStyle(.balanced)
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 7) {
                    Image(systemName: "books.vertical.fill")
                        .font(.title2)
                        .foregroundStyle(Ink.gold)
                        .frame(width: 46, height: 46)
                        .background(Ink.goldSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    Text("Scholar Hacker")
                        .font(.headline)
                        .fontDesign(.serif)
                        .foregroundStyle(Ink.ink)
                    Text("学术研究图书馆")
                        .font(.caption)
                        .foregroundStyle(Ink.muted)
                }
                VStack(spacing: 6) {
                    ForEach(AppSection.allCases) { item in
                        Button {
                            section = item
                        } label: {
                            HStack(spacing: 11) {
                                Image(systemName: item.icon)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(section == item ? Ink.gold : Ink.muted)
                                    .frame(width: 24)
                                Text(item.title)
                                    .font(.body.weight(section == item ? .semibold : .medium))
                                    .foregroundStyle(section == item ? Ink.ink : Ink.inkDim)
                                Spacer()
                                if item == .library {
                                    Text("\(store.data.order.count)")
                                        .font(.caption.weight(.bold).monospacedDigit())
                                        .foregroundStyle(Ink.faint)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 12)
                            .frame(height: 44)
                            .contentShape(Rectangle())
                            .background(section == item ? Ink.goldSoft : Color.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(section == item ? Ink.gold.opacity(0.3) : Color.clear, lineWidth: 1))
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(item.title)
                        .accessibilityAddTraits(section == item ? .isSelected : [])
                    }
                }
                VStack(alignment: .leading, spacing: 5) {
                    Rectangle().fill(Ink.line).frame(height: 1)
                    Label(store.isICloudRoot ? "iCloud Drive 已连接" : "存储于本机", systemImage: store.isICloudRoot ? "icloud" : "internaldrive")
                        .font(.caption)
                        .foregroundStyle(Ink.muted)
                    Text("\(store.data.order.count) 篇文献 · \(fmtBytes(store.totalBytes))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Ink.faint)
                }
            }
            .padding(16)
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private var detail: some View {
        switch section {
        case .library:
            withToasts(
                NavigationStack {
                    LibraryHomeView(
                        onOpenDetail: { detailTarget = DetailTarget(id: $0) },
                        onOpenPDF: { id, page in pdfTarget = PDFTarget(id: id, page: page) },
                        onOpenAI: { aiTarget = AITarget(id: $0) },
                        onImport: { showImporter = true }
                    )
                    .navigationTitle("书库")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { libraryToolbar }
                }
            )
        case .browse:
            withToasts(
                NavigationStack {
                    BrowseView(
                        onOpenDetail: { detailTarget = DetailTarget(id: $0) },
                        onOpenPDF: { id, page in pdfTarget = PDFTarget(id: id, page: page) },
                        onOpenAI: { aiTarget = AITarget(id: $0) }
                    )
                    .navigationTitle("浏览")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { browseToolbar }
                }
            )
        case .search:
            withToasts(
                NavigationStack {
                    SearchResultsView(
                        onOpenDetail: { detailTarget = DetailTarget(id: $0) },
                        onOpenPDF: { id, page in pdfTarget = PDFTarget(id: id, page: page) },
                        onOpenAI: { aiTarget = AITarget(id: $0) }
                    )
                    .navigationTitle("搜索")
                    .navigationBarTitleDisplayMode(.inline)
                    .searchable(
                        text: Binding(get: { store.query }, set: { store.query = $0 }),
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "标题、作者、主题、标签"
                    )
                }
            )
        case .settings:
            NavigationStack { SettingsView(showsDone: false) }
        }
    }

    private var libraryTab: some View {
        withToasts(
            NavigationStack {
                LibraryHomeView(
                    onOpenDetail: { detailTarget = DetailTarget(id: $0) },
                    onOpenPDF: { id, page in pdfTarget = PDFTarget(id: id, page: page) },
                    onOpenAI: { aiTarget = AITarget(id: $0) },
                    onImport: { showImporter = true }
                )
                .navigationTitle("书库")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { libraryToolbar }
            }
        )
    }

    private var browseTab: some View {
        withToasts(
            NavigationStack {
                BrowseView(
                    onOpenDetail: { detailTarget = DetailTarget(id: $0) },
                    onOpenPDF: { id, page in pdfTarget = PDFTarget(id: id, page: page) },
                    onOpenAI: { aiTarget = AITarget(id: $0) }
                )
                .navigationTitle("浏览")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { browseToolbar }
            }
        )
    }

    private var searchTab: some View {
        withToasts(
            NavigationStack {
                SearchResultsView(
                    onOpenDetail: { detailTarget = DetailTarget(id: $0) },
                    onOpenPDF: { id, page in pdfTarget = PDFTarget(id: id, page: page) },
                    onOpenAI: { aiTarget = AITarget(id: $0) }
                )
                .navigationTitle("搜索")
                .navigationBarTitleDisplayMode(.inline)
                .searchable(
                    text: Binding(get: { store.query }, set: { store.query = $0 }),
                    placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "标题、作者、主题、标签"
                )
            }
        )
    }

    private var settingsTab: some View {
        NavigationStack { SettingsView(showsDone: false) }
    }

    private func withToasts(_ view: some View) -> some View {
        view.overlay(alignment: .bottom) {
            ToastStack(toasts: store.toasts)
                .animation(.spring(duration: 0.35), value: store.toasts.map(\.id))
        }
    }

    @ToolbarContentBuilder
    private var libraryToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Menu {
                Picker("排序", selection: Binding(get: { store.sort }, set: { store.sort = $0 })) {
                    ForEach(SortKey.allCases) { key in Text(key.label).tag(key) }
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
            }
            .accessibilityLabel("排序方式")
            Button {
                store.layout = store.layout == "grid" ? "list" : "grid"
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
            Button { showImporter = true } label: { Image(systemName: "plus") }
                .accessibilityLabel("导入 PDF")
        }
    }

    @ToolbarContentBuilder
    private var browseToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Menu {
                Picker("排序", selection: Binding(get: { store.sort }, set: { store.sort = $0 })) {
                    ForEach(SortKey.allCases) { key in Text(key.label).tag(key) }
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
            }
            .accessibilityLabel("浏览结果排序")
            if store.hasBrowseFilter {
                Button { store.clearBrowseFilters() } label: { Label("清除筛选", systemImage: "xmark.circle") }
            }
        }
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
}
