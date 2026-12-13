import SwiftUI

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
                .padding(.bottom, 74)
                .animation(.spring(duration: 0.35), value: store.toasts.map(\.id))

            PhoneTabBar()
                .padding(.horizontal, V3.Phone.tabSide)
                .padding(.bottom, V3.Phone.tabBottom)
        }
        .ignoresSafeArea(edges: .bottom)
        .fullScreenCover(isPresented: $router.phoneAsk) { PhoneAskShell().environment(router) }
        .fullScreenCover(isPresented: $router.phoneMap) { PhoneMapShell().environment(router) }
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
            .accessibilityLabel("问书库")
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
        .accessibilityLabel(t.title)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityValue(badge > 0 ? Text("\(badge)") : Text(""))
    }
}

// MARK: - 整理（卡堆在 M2 · T-U5 完成）

struct PhoneTriageView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    @State private var showMenu = false

    var body: some View {
        let empty = store.data.order.isEmpty
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("AI 已编目 · 待你确认").font(.footnote).foregroundStyle(V3.label2)
                    HStack(spacing: 8) {
                        Text("待整理")
                        if !empty { Text("\(store.pendingDocs.count)").foregroundStyle(V3.tint) }
                    }
                    .font(.system(size: 34, weight: .bold))
                }
                Spacer()
                Button { router.phoneMap = true } label: { Image(systemName: "point.3.connected.trianglepath.dotted") }
                    .buttonStyle(V3IconButtonStyle(glass: true))
                    .accessibilityLabel("知识地图")
            }
            .padding(.horizontal, 20)

            ZStack {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(V3.cell)
                    .shadow(color: .black.opacity(0.12), radius: 20, y: 14)
                if empty {
                    VStack(spacing: 0) {
                        Image(systemName: "tray").font(.system(size: 54)).foregroundStyle(V3.tint)
                        Text("还没有文献").font(.title3.weight(.semibold)).padding(.top, 10)
                        Text("导入 PDF 或粘贴链接，AI 会自动编目并建议主题。").font(.subheadline).foregroundStyle(V3.label2)
                            .multilineTextAlignment(.center).padding(.top, 6).padding(.bottom, 16)
                        Button { showMenu = true } label: { Label("导入文献", systemImage: "plus") }
                            .buttonStyle(V3ButtonStyle(filled: true))
                            .popover(isPresented: $showMenu) { ImportMenuContent().environment(router) }
                    }
                    .padding(20)
                } else {
                    Text("开发中 · M2 · T-U5").font(.subheadline).foregroundStyle(V3.label2)
                }
            }
            .frame(height: 520)
            .padding(.horizontal, 18)
            .padding(.top, 8)
            Spacer()
        }
        .padding(.top, 58)
        .background(V3.canvas.ignoresSafeArea())
        .ignoresSafeArea(edges: .top)
    }
}

// MARK: - 比较（M4 · T-U9）

struct PhoneCompareView: View {
    var body: some View {
        ZStack {
            V3.canvas.ignoresSafeArea()
            MilestonePlaceholder(icon: "tablecells", title: "比较", milestone: "M4 · T-U9", width: 340)
        }
    }
}

// MARK: - 书库（G-03，含设置 G-05、导入 G-06、搜索 G-07）

struct PhoneLibraryView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    @State private var showMenu = false
    @FocusState private var searchFocused: Bool

    var body: some View {
        @Bindable var router = router
        let docs = store.data.order.compactMap { store.data.docs[$0] }
        let list = router.libraryTopic.map { tid in docs.filter { ($0.topicIds ?? []).contains(tid) } } ?? docs
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Spacer()
                    Button { showMenu = true } label: { Image(systemName: "plus") }
                        .buttonStyle(V3IconButtonStyle(glass: true))
                        .accessibilityLabel("导入")
                        .popover(isPresented: $showMenu) { ImportMenuContent().environment(router) }
                    Button { router.showSettings = true } label: { Image(systemName: "gearshape") }
                        .buttonStyle(V3IconButtonStyle(glass: true))
                        .accessibilityLabel("设置")
                }
                .padding(.horizontal, 16)

                Text("书库").font(.system(size: 34, weight: .bold)).padding(.horizontal, 20).padding(.bottom, 8)

                HStack(spacing: 6) {
                    TextField("搜索文献、概念、摘录", text: $router.searchText)
                        .focused($searchFocused)
                        .submitLabel(.search)
                    if router.searchActive || searchFocused {
                        Button("取消") {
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
                        Image(systemName: "books.vertical").font(.system(size: 48)).foregroundStyle(V3.tint)
                        Text("书库是空的").font(.title3.weight(.semibold)).padding(.top, 10)
                        Text("点右上角 ＋ 导入 PDF 或粘贴链接").font(.subheadline).foregroundStyle(V3.label2)
                            .padding(.top, 6).padding(.bottom, 16)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 30).padding(.vertical, 80)
                } else {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            V3Chip(on: router.libraryTopic == nil, action: { router.libraryTopic = nil }) {
                                Text("全部 · \(docs.count)")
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
                            libraryRow(doc, separator: i > 0)
                        }
                    }
                }
            }
            .padding(.top, 58)
            .padding(.bottom, 110)
        }
        .scrollIndicators(.hidden)
        .background(V3.bg.ignoresSafeArea())
        .ignoresSafeArea(edges: .top)
        .scrollDismissesKeyboard(.immediately)
    }

    private func libraryRow(_ doc: Doc, separator: Bool) -> some View {
        let topics = store.topics(of: doc)
        let cardCount = store.knowledge.cards(forDoc: doc.id).count
        return Button { router.openDetail(doc.id) } label: {
            HStack(alignment: .top, spacing: 12) {
                DocThumb(doc: doc, width: 40)
                VStack(alignment: .leading, spacing: 0) {
                    Text(doc.title).font(.system(size: 16, weight: .semibold, design: .serif)).lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text([doc.short, doc.venue].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.footnote).foregroundStyle(V3.label2).lineLimit(1).padding(.top, 2)
                    HStack(spacing: 6) {
                        ForEach(topics) { TopicDot(color: $0.color, size: 8) }
                        if cardCount > 0 {
                            Label("\(cardCount) 张知识卡", systemImage: "note.text").labelStyle(TightLabelStyle(spacing: 3))
                        }
                    }
                    .font(.caption).foregroundStyle(V3.label2).padding(.top, 5)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(V3.label)
            .padding(.horizontal, 20).padding(.vertical, 10)
            .overlay(alignment: .top) {
                if separator { Rectangle().fill(V3.separator).frame(height: 0.5).padding(.leading, 72 - 20).padding(.leading, 20) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 问书库（M4 · T-U11）与简化地图（M2 · G-04）的外壳

struct PhoneAskShell: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    var body: some View {
        ZStack(alignment: .top) {
            V3.bg.ignoresSafeArea()
            if store.data.order.isEmpty {
                AskEmptyCard(width: 340).padding(.horizontal, 31).frame(maxHeight: .infinity)
            } else {
                MilestonePlaceholder(icon: "sparkles", title: "问书库", milestone: "M4 · T-U11", width: 340)
                    .frame(maxHeight: .infinity)
            }
            HStack {
                Button { router.phoneAsk = false } label: { Image(systemName: "chevron.backward") }
                    .buttonStyle(V3IconButtonStyle(glass: true))
                    .accessibilityLabel("返回")
                Spacer()
                Label("问书库 · \(store.data.order.count) 篇", systemImage: "square.3.layers.3d")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 14).frame(height: 40)
                    .v3Glass(in: Capsule())
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
        }
    }
}

struct PhoneMapShell: View {
    @Environment(ShellRouter.self) private var router
    var body: some View {
        ZStack(alignment: .top) {
            DotCanvas()
            MilestonePlaceholder(icon: "point.3.connected.trianglepath.dotted", title: "知识地图", milestone: "M2 · G-04", width: 340)
                .frame(maxHeight: .infinity)
            HStack {
                Button { router.phoneMap = false } label: { Image(systemName: "chevron.backward") }
                    .buttonStyle(V3IconButtonStyle(glass: true))
                    .accessibilityLabel("返回")
                Spacer()
                Text("知识地图").font(.system(size: 15, weight: .semibold))
                    .padding(.horizontal, 16).frame(height: 40)
                    .v3Glass(in: Capsule())
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
        }
    }
}
