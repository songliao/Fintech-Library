import SwiftUI
import UniformTypeIdentifiers

/// V3 应用骨架（T-U1）。regular 宽度用 iPad 悬浮侧栏布局；compact 宽度（iPhone、iPad 分屏 1/3、1/2）一律用 iPhone 布局（G-02）。
/// 现有功能（详情、PDF 阅读、AI 重排、导入、链接导入、设置、用学术骇客打开）原样挂在这里（T-U12）。
struct AppShell: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var router = ShellRouter()
    @State private var inbox = IncomingPDFs.shared

    var body: some View {
        @Bindable var router = router
        Group {
            if hSize == .regular {
                PadShell()
            } else {
                PhoneShell()
            }
        }
        .environment(router)
        .tint(V3.tint)
        // 原型图标在 1em 方框内约占 0.7，SF Symbols 用小号比例才等大
        .imageScale(.small)
        .modifier(TracksTypeSize())
        .v3Motion()
        .onOpenURL { url in inbox.accept([url]) }
        .task { consumeIncomingPDFs() }
        .onChange(of: inbox.pending.count) { _, _ in consumeIncomingPDFs() }
        .sheet(item: $router.detailTarget) { target in
            DetailView(
                id: target.id,
                onPDF: { id, page in router.openPDF(id, page: page) },
                onAI: { id in router.openAI(id) },
                onReflow: { id in router.openAI(id, reformat: true) },
                onFilter: { kind, value in applyDetailFilter(kind, value: value) }
            )
            .imageScale(.medium)
        }
        .fullScreenCover(item: $router.pdfTarget) { target in
            PDFReaderView(target: target, onBackToDetail: { router.returnToDetail(target.id) })
                .imageScale(.medium)
        }
        .fullScreenCover(item: $router.aiTarget) { target in
            AIReaderView(id: target.id, reformat: target.reformat, onBackToDetail: { router.returnToDetail(target.id) })
                .imageScale(.medium)
        }
        .fileImporter(isPresented: $router.showImporter, allowedContentTypes: [.pdf], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { store.importPDFs(urls) }
        }
        .sheet(isPresented: $router.showAddLink) {
            AddLinkView()
        }
        .sheet(isPresented: $router.showSettings) {
            // G-05：iPad 为居中表单，iPhone 为底部全高表单
            SettingsView()
        }
    }

    /// 详情页点研究主题 → iPad 在地图上聚焦该主题，iPhone 在书库按主题筛选；点标签 → 用标签搜索
    private func applyDetailFilter(_ kind: DetailFilterKind, value: String) {
        router.detailTarget = nil
        switch kind {
        case .topic:
            let tid = store.knowledge.topics.first { $0.name == value }?.id
            router.focusTopic = tid
            router.libraryTopic = tid
            router.go(.atlas)
            router.tab = .library
        case .tag:
            router.searchText = value
            router.searchActive = true
            router.tab = .library
        }
    }

    /// 其他 App「用学术骇客打开」送来的 PDF：导入后直接打开原文（沿用现有行为）
    private func consumeIncomingPDFs() {
        let urls = inbox.drain()
        guard !urls.isEmpty else { return }
        store.importPDFs(urls) { ids in
            guard let id = ids.first else { return }
            router.openPDF(id)
        }
    }
}

// MARK: - G-06 导入菜单

struct ImportMenuContent: View {
    @Environment(ShellRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            menuRow("doc", "Import PDF") {
                dismiss()
                router.showImporter = true
            }
            menuRow("link", "Import from link") {
                dismiss()
                router.showAddLink = true
            }
            Divider().padding(.vertical, 4)
            Text("You can also open a PDF from WeChat, Mail, Safari or Files with “Open in Scholar Hacker”. After import, AI catalogs it and puts it in Inbox.")
                .font(.caption)
                .foregroundStyle(V3.label2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 6)
        }
        .padding(.vertical, 6)
        .frame(width: 290)
        .presentationCompactAdaptation(.popover)
    }

    private func menuRow(_ icon: String, _ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.v3(18, upTo: .xxLarge)).foregroundStyle(V3.label2).frame(width: 22)
                Text(title).font(.v3(15)).foregroundStyle(V3.label)
                Spacer()
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
