import SwiftUI

/// 原型的顶部按钮距屏幕顶 54、底部工具栏距屏幕底 26（不按安全区算）；小屏与键盘弹出时退回安全区内 8pt
enum PhoneChrome {
    static func top(safe: CGFloat) -> CGFloat { min(8, max(-8, 54 - safe)) }
    static func bottom(safe: CGFloat) -> CGFloat { safe > 60 ? 8 : max(-8, 26 - safe) }
}

/// iPhone 骨架（§4.1）：底部玻璃标签栏 3 项（整理、比较、书库）+ 右侧 ✨ FAB 进入问书库
struct PhoneShell: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        ZStack(alignment: .bottom) {
            Group {
                switch router.tab {
                case .triage: PhoneTriageView()
                case .compare: PhoneCompareView()
                case .library: PhoneLibraryView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            ToastStack(toasts: store.toasts)
                .padding(.bottom, 80) // 原型：iPhone Toast 距底 104
                .animation(.spring(duration: 0.35), value: store.toasts.map(\.id))

            OfflineBanner(phone: true).padding(.bottom, 98)

            PhoneTabBar()
                .padding(.horizontal, V3.Phone.tabSide)
                .padding(.bottom, V3.Phone.tabBottom)
        }
        .ignoresSafeArea(edges: .bottom)
        .fullScreenCover(isPresented: $router.phoneAsk) { PhoneAskShell().environment(router).v3Motion() }
        .fullScreenCover(isPresented: $router.phoneMap) { PhoneMapShell().environment(router).v3Motion() }
        .fullScreenCover(isPresented: $router.phoneReader) {
            if let id = defaultReaderDoc(store, preferred: router.readerDoc) {
                PhoneReaderView(docId: id).environment(router).id(id).v3Motion()
            }
        }
    }
}

struct PhoneTabBar: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router

    var body: some View {
        let pending = store.data.order.isEmpty ? 0 : store.pendingDocs.count
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                ForEach(PhoneTab.allCases) { t in
                    tabButton(t, badge: t == .triage ? pending : 0)
                }
            }
            .padding(.horizontal, 6)
            .frame(height: V3.Phone.tabHeight)
            .v3Glass(in: Capsule())

            Button { router.phoneAsk = true } label: {
                Image(systemName: "sparkles")
                    .font(.system(size: 24))
                    .foregroundStyle(.white)
                    .frame(width: 62, height: 62)
                    .v3Glass(in: Circle(), tint: V3.tint, interactive: true)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Ask library")
        }
    }

    private func tabButton(_ t: PhoneTab, badge: Int) -> some View {
        let on = router.tab == t
        return Button { router.tab = t } label: {
            VStack(spacing: 2) {
                Image(systemName: t.icon).font(.system(size: 23))
                Text(t.title).font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(on ? V3.tint : V3.label)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(on ? V3.fill3 : .clear, in: Capsule())
            .overlay(alignment: .topTrailing) {
                if badge > 0 {
                    Text("\(badge)").font(.system(size: 10)).foregroundStyle(.white)
                        .frame(minWidth: 17, minHeight: 17)
                        .background(V3.red, in: Capsule())
                        .padding(.top, 4).padding(.trailing, 18)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .v3LargeContent(t.title, icon: t.icon)
        .accessibilityLabel(t.title)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityValue(badge > 0 ? Text("\(badge)") : Text(""))
    }
}

// MARK: - 书库（G-03，含设置 G-05、导入 G-06、搜索 G-07）

struct PhoneLibraryView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    @State private var showMenu = false
    @FocusState private var searchFocused: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        @Bindable var router = router
        let docs = store.data.order.compactMap { store.data.docs[$0] }
        let counts = store.knowledge.cardCounts
        let list = router.libraryTopic.map { tid in docs.filter { ($0.topicIds ?? []).contains(tid) } } ?? docs
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Spacer()
                    Button { showMenu = true } label: { Image(systemName: "plus") }
                        .buttonStyle(V3IconButtonStyle(glass: true))
                        .accessibilityLabel("Import")
                        .v3Popover(isPresented: $showMenu) { ImportMenuContent().environment(router) }
                    Button { router.showSettings = true } label: { Image(systemName: "gearshape") }
                        .buttonStyle(V3IconButtonStyle(glass: true))
                        .accessibilityLabel("Settings")
                }
                .padding(.horizontal, 16)

                Text("Library").font(.v3(34, weight: .bold)).padding(.horizontal, 20).padding(.top, 2).padding(.bottom, 11)

                HStack(spacing: 6) {
                    TextField("Search papers, concepts, excerpts", text: $router.searchText)
                        .focused($searchFocused)
                        .submitLabel(.search)
                    if router.searchActive || searchFocused {
                        Button("Cancel") {
                            router.searchText = ""
                            router.searchActive = false
                            searchFocused = false
                        }
                        .foregroundStyle(V3.tint)
                    }
                }
                .modifier(V3SearchFieldStyle())
                .padding(.horizontal, 16).padding(.bottom, 10)
                .onChange(of: router.searchText) { _, v in router.searchActive = !v.isEmpty }

                if router.searchActive && !router.searchText.isEmpty {
                    V3SearchResults().padding(.horizontal, 16)
                } else if docs.isEmpty {
                    VStack(spacing: 0) {
                        Image(systemName: "books.vertical").font(.v3(48)).foregroundStyle(V3.tint)
                        Text("Your library is empty").font(.title3.weight(.semibold)).padding(.top, 10)
                        Text("Tap ＋ at the top right to import a PDF or paste a link").font(.subheadline).foregroundStyle(V3.label2)
                            .padding(.top, 6).padding(.bottom, 16)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 30).padding(.vertical, 80)
                } else {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            V3Chip(on: router.libraryTopic == nil, action: { router.libraryTopic = nil }) {
                                Text("All · \(docs.count)")
                            }
                            .accessibilityIdentifier("topic-chip-all")
                            ForEach(store.knowledge.topics) { t in
                                V3Chip(on: router.libraryTopic == t.id, action: { router.libraryTopic = t.id }) {
                                    TopicDot(color: t.color, size: 8)
                                    Text(t.name)
                                }
                                .accessibilityIdentifier("topic-chip")
                            }
                        }
                        .padding(.horizontal, 16).padding(.bottom, 12)
                    }
                    .scrollIndicators(.hidden)

                    LazyVStack(spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, doc in
                            libraryRow(doc, separator: i > 0, cardCount: counts[doc.id] ?? 0)
                        }
                    }
                }
            }
            .padding(.top, 58)
            .padding(.bottom, 110)
            .containerRelativeFrame(.horizontal)
        }
        .scrollIndicators(.hidden)
        .background(V3.bg.ignoresSafeArea())
        .ignoresSafeArea(edges: .top)
        .scrollDismissesKeyboard(.immediately)
    }

    private func libraryRow(_ doc: Doc, separator: Bool, cardCount: Int) -> some View {
        let topics = store.topics(of: doc)
        return Group {
            HStack(alignment: .top, spacing: 12) {
                DocThumb(doc: doc, width: 40)
                VStack(alignment: .leading, spacing: 0) {
                    Text(doc.title).font(.v3(16, weight: .semibold, design: .serif)).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        .multilineTextAlignment(.leading)
                    Text([doc.short, doc.venue].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.footnote).foregroundStyle(V3.label2).lineLimit(typeSize.isAccessibilitySize ? nil : 1).padding(.top, 2)
                    HStack(spacing: 6) {
                        ForEach(topics) { TopicDot(color: $0.color, size: 8) }
                        if cardCount > 0 {
                            Label("\(cardCount) cards", systemImage: "note.text").labelStyle(TightLabelStyle(spacing: 3))
                        }
                    }
                    .font(.caption).foregroundStyle(V3.label2).padding(.top, 5)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(V3.label)
            .padding(.horizontal, 20).padding(.vertical, 11.5)
            .overlay(alignment: .top) {
                if separator { Rectangle().fill(V3.separator).frame(height: 0.5).padding(.leading, 72 - 20).padding(.leading, 20) }
            }
            .contentShape(Rectangle())
        }
        .onTapGesture { router.read(doc.id) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { router.read(doc.id) }
        // G-35（待确认）：文献详情（编目信息、AI 文献管理员、删除等现有功能）的入口
        .contextMenu {
            Button { router.openDetail(doc.id) } label: { Label("Paper details", systemImage: "info.circle") }
        }
    }
}
