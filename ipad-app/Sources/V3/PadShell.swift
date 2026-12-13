import SwiftUI

/// iPad 骨架（§4.1、G-01）：全屏内容 + 悬浮玻璃侧栏。不显示系统导航栏。
struct PadShell: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router

    var body: some View {
        GeometryReader { geo in
            let portrait = geo.size.height > geo.size.width
            let leading = portrait ? V3.Pad.portraitLeading : V3.Pad.contentLeading
            ZStack(alignment: .topLeading) {
                content(leading: leading)
                    .frame(width: geo.size.width, height: geo.size.height)

                if router.section == .reader && !store.data.order.isEmpty {
                    // 读写分屏不显示侧栏，返回在左栏 Dock 里
                } else if router.section == .reader {
                    // 空书库时的读写分屏：左上返回（原型 readerEmpty）
                    Button { router.go(.atlas) } label: { Image(systemName: "chevron.backward") }
                        .buttonStyle(V3IconButtonStyle(glass: true))
                        .offset(x: V3.Pad.sideLeft, y: V3.Pad.sideTop)
                        .accessibilityLabel("Back")
                } else if portrait {
                    if router.sidebarOpen {
                        Color.black.opacity(0.22)
                            .ignoresSafeArea()
                            .onTapGesture { router.sidebarOpen = false }
                            .transition(.opacity)
                        PadSidebar(portrait: true)
                            .frame(width: V3.Pad.sideWidth, height: geo.size.height - V3.Pad.sideTop - V3.Pad.sideBottom)
                            .offset(x: V3.Pad.sideLeft, y: V3.Pad.sideTop)
                            .transition(.move(edge: .leading).combined(with: .opacity))
                    } else {
                        Button { router.sidebarOpen = true } label: { Image(systemName: "sidebar.left") }
                            .buttonStyle(V3IconButtonStyle(glass: true))
                            .offset(x: V3.Pad.sideLeft, y: V3.Pad.sideTop)
                            .accessibilityLabel("Show sidebar")
                    }
                } else {
                    PadSidebar(portrait: false)
                        .frame(width: V3.Pad.sideWidth, height: geo.size.height - V3.Pad.sideTop - V3.Pad.sideBottom)
                        .offset(x: V3.Pad.sideLeft, y: V3.Pad.sideTop)
                }

                if router.searchActive && !router.searchText.isEmpty {
                    PadSearchPane()
                        .frame(width: geo.size.width - (portrait ? 14 : V3.Pad.contentLeading) - 14,
                               height: geo.size.height - (portrait ? 100 : V3.Pad.sideTop) - V3.Pad.sideBottom)
                        .offset(x: portrait ? 14 : V3.Pad.contentLeading, y: portrait ? 100 : V3.Pad.sideTop)
                        .transition(.opacity)
                        .zIndex(2)
                }
            }
            .overlay(alignment: .bottom) {
                // 原型：iPad Toast 距底 40（ToastStack 自带 24）
                ToastStack(toasts: store.toasts)
                    .padding(.bottom, 16)
                    .animation(.spring(duration: 0.35), value: store.toasts.map(\.id))
            }
            .overlay(alignment: .top) { OfflineBanner().padding(.top, V3.Pad.sideTop) }
            .animation(.spring(duration: 0.3), value: router.sidebarOpen)
        }
        .ignoresSafeArea()
        .toolbar(.hidden, for: .navigationBar)
    }

    @ViewBuilder
    private func content(leading: CGFloat) -> some View {
        let empty = store.data.order.isEmpty
        switch router.section {
        case .atlas:
            ZStack {
                DotCanvas()
                if empty {
                    AtlasEmptyCard()
                } else {
                    PadAtlas()
                }
            }
        case .matrix:
            PadMatrixView()
        case .ask:
            ZStack {
                V3.canvas.ignoresSafeArea()
                if empty {
                    AskEmptyCard()
                } else {
                    PadAskView()
                }
            }
        case .reader:
            ZStack {
                V3.canvas.ignoresSafeArea()
                if empty {
                    ReaderEmptyCard()
                } else {
                    if let id = defaultReaderDoc(store, preferred: router.readerDoc) {
                        SplitReaderView(docId: id).id(id)
                    }
                }
            }
        }
    }
}

// MARK: - 侧栏

struct PadSidebar: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    var portrait: Bool
    @FocusState private var searchFocused: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        @Bindable var router = router
        let empty = store.data.order.isEmpty
        VStack(alignment: .leading, spacing: 0) {
            // 品牌行
            HStack(spacing: 10) {
                Text("S")
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(V3.brandGradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Research Atlas").font(.v3(15, weight: .semibold))
                    Text(statsLine).font(.caption).foregroundStyle(V3.label2).lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                }
                .frame(minHeight: 37)
                Spacer(minLength: 0)
                if portrait {
                    Button { router.sidebarOpen = false } label: { Image(systemName: "sidebar.left") }
                        .buttonStyle(V3IconButtonStyle(size: 36))
                        .accessibilityLabel("Hide sidebar")
                }
            }
            .padding(.horizontal, 6).padding(.bottom, 12)

            // 搜索（G-07）
            TextField("Search papers, concepts, excerpts", text: $router.searchText)
                .focused($searchFocused)
                .submitLabel(.search)
                .modifier(V3SearchFieldStyle())
                .font(.v3(15))
                .padding(.horizontal, 4).padding(.bottom, 10)
                .onChange(of: router.searchText) { _, v in router.searchActive = !v.isEmpty }
                .onChange(of: router.searchFocusTick) { _, _ in searchFocused = true }

            ScrollView {
            VStack(alignment: .leading, spacing: 0) {
            ForEach(PadSection.allCases) { s in
                navItem(icon: s.icon, title: s.title, on: router.section == s && !router.inboxOpen && !router.searchActive) {
                    searchFocused = false
                    router.searchText = ""
                    router.go(s)
                }
            }
            let pending = empty ? 0 : store.pendingDocs.count
            navItem(icon: "tray", title: "Inbox", on: router.inboxOpen && router.section == .atlas && !router.searchActive,
                    badge: pending) {
                router.searchText = ""
                router.searchActive = false
                router.section = .atlas
                router.inboxOpen.toggle()
                router.sidebarOpen = false
            }
            .padding(.top, 4)

            Text("Research topics").font(.footnote.weight(.semibold)).foregroundStyle(V3.label2)
                .padding(.horizontal, 10).padding(.top, 16).padding(.bottom, 6)
            if store.knowledge.topics.isEmpty {
                Text("No topics yet. After you import papers, AI suggests a topic for each.")
                    .font(.footnote).foregroundStyle(V3.label3).padding(.horizontal, 10)
            } else {
                ForEach(store.knowledge.topics) { t in
                    topicRow(t)
                }
            }
            }
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            Spacer(minLength: 8)

            HStack(spacing: 8) {
                Button { router.showImportMenu = true } label: { Label("Import", systemImage: "plus").frame(maxWidth: .infinity) }
                    .buttonStyle(V3ButtonStyle())
                    .v3Popover(isPresented: $router.showImportMenu, edge: .bottom) { ImportMenuContent().environment(router) }
                Button { router.showSettings = true } label: { Image(systemName: "gearshape") }
                    .buttonStyle(V3IconButtonStyle(size: 36, background: V3.fill3))
                    .accessibilityLabel("Settings")
            }
            .padding(.horizontal, 6)
        }
        .padding(.horizontal, 12).padding(.vertical, 16)
        .v3Panel()
    }

    private var statsLine: String {
        let n = store.data.order.count, m = store.knowledge.topics.count, k = store.knowledge.cards.count
        return String(localized: "Papers \(n) · Topics \(m) · Cards \(k)")
    }

    private func navItem(icon: String, title: LocalizedStringKey, on: Bool, badge: Int = 0, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.v3(14, upTo: .xxLarge)).frame(width: 18)
                Text(title)
                Spacer(minLength: 0)
                if badge > 0 {
                    Text("\(badge)").font(.v3(13).monospacedDigit()).foregroundStyle(.white)
                        .padding(.horizontal, 7).frame(minHeight: 18)
                        .background(V3.red, in: Capsule())
                }
            }
            .font(.v3(15, weight: on ? .semibold : .regular))
            .foregroundStyle(on ? V3.tint : V3.label)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .frame(minHeight: 38)
            .background(on ? V3.tintSoft : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(badge > 0 ? Text("\(badge)") : Text(""))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func topicRow(_ t: Topic) -> some View {
        let on = router.focusTopic == t.id
        return Button {
            // 矩阵屏：切换矩阵主题；其他屏：回到地图并聚焦该主题
            if router.section == .matrix && !router.searchActive {
                router.focusTopic = t.id
                router.sidebarOpen = false
            } else {
                router.focusTopic = on ? nil : t.id
                router.go(.atlas)
            }
        } label: {
            HStack(spacing: 10) {
                TopicDot(color: t.color)
                Text(t.name).lineLimit(typeSize.isAccessibilitySize ? nil : 1).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text("\(store.docs(inTopic: t.id).count)").font(.v3(13)).foregroundStyle(V3.label2)
            }
            .font(.v3(15, weight: on ? .semibold : .regular))
            .foregroundStyle(on ? V3.tint : V3.label)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .frame(minHeight: 38)
            .background(on ? V3.tintSoft : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - G-32 空态

struct AtlasEmptyCard: View {
    @Environment(ShellRouter.self) private var router
    var body: some View {
        V3EmptyCard(icon: "point.3.connected.trianglepath.dotted", title: "Start with your first paper",
                    message: "After you import a PDF or paste a link, the AI librarian catalogs it and suggests a research topic. Topics and papers then connect here as a knowledge map.") {
            HStack(spacing: 10) {
                Button { router.showImporter = true } label: { Label("Import PDF", systemImage: "doc") }
                    .buttonStyle(V3ButtonStyle(filled: true))
                Button { router.showAddLink = true } label: { Label("Import from link", systemImage: "link") }
                    .buttonStyle(V3ButtonStyle())
            }
        }
    }
}

struct AskEmptyCard: View {
    @Environment(ShellRouter.self) private var router
    @State private var showMenu = false
    var width: CGFloat = 460
    var body: some View {
        V3EmptyCard(icon: "bubble.left", title: "Your library is still empty",
                    message: "Once you import papers, you can ask questions based on their text. Every answer cites the source pages.", width: width) {
            Button { showMenu = true } label: { Label("Import papers", systemImage: "plus") }
                .buttonStyle(V3ButtonStyle(filled: true))
                .v3Popover(isPresented: $showMenu) { ImportMenuContent().environment(router) }
        }
    }
}

struct ReaderEmptyCard: View {
    @Environment(ShellRouter.self) private var router
    @State private var showMenu = false
    var width: CGFloat = 460
    var body: some View {
        V3EmptyCard(icon: "rectangle.split.2x1", title: "Nothing to read yet",
                    message: "Import a paper, then turn paragraphs into cards as you read.", width: width) {
            Button { showMenu = true } label: { Label("Import papers", systemImage: "plus") }
                .buttonStyle(V3ButtonStyle(filled: true))
                .v3Popover(isPresented: $showMenu) { ImportMenuContent().environment(router) }
        }
    }
}

/// 知识地图屏（§4.2）：画布 + 检查器 / 待整理面板 + Dock
struct PadAtlas: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router

    var body: some View {
        GeometryReader { geo in
            let portrait = geo.size.height > geo.size.width
            let w = geo.size.width, h = geo.size.height
            let region = portrait
                ? CGRect(x: 30, y: 110, width: w - 60, height: h - 96 - 410 - 20 - 110)
                : CGRect(x: V3.Pad.sideLeft + V3.Pad.sideWidth + 30, y: 96,
                         width: w - (V3.Pad.sideLeft + V3.Pad.sideWidth + 30) - (14 + V3.Pad.inspectorWidth + 30),
                         height: h - 96 - V3.Pad.dockBottom - V3.Pad.dockHeight - 30)
            ZStack(alignment: .topLeading) {
                AtlasMapView(region: region)
                if router.inboxOpen {
                    InspectorSlot(portrait: portrait, size: geo.size) { PadInboxPanel() }
                } else if let id = router.selectedDoc, let doc = store.data.docs[id] {
                    InspectorSlot(portrait: portrait, size: geo.size) { PadInspector(doc: doc, portrait: portrait) }
                        .id(id)
                }
                AtlasDock(onSearch: {
                    router.sidebarOpen = true
                    router.searchFocusTick += 1
                })
                .frame(width: w, height: h - V3.Pad.dockBottom, alignment: .bottom)
            }
            .animation(.easeInOut(duration: 0.25), value: router.inboxOpen)
        }
        .onAppear(perform: ensureSelection)
        .onChange(of: store.data.order) { _, _ in ensureSelection() }
    }

    private func ensureSelection() {
        if router.selectedDoc.flatMap({ store.data.docs[$0] }) == nil {
            router.selectedDoc = store.data.order.first { store.data.docs[$0]?.triageStatus == .accepted } ?? store.data.order.first
        }
    }
}
