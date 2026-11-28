import SwiftUI

struct DetailView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSize
    let id: String
    var onPDF: (String, Int) -> Void
    var onAI: (String) -> Void
    var onEdit: (String) -> Void

    @State private var newTag = ""
    @State private var showShare = false
    @State private var confirmDelete = false

    private var doc: Doc? { store.data.docs[id] }
    private var compact: Bool { hSize == .compact }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let doc {
                    VStack(alignment: .leading, spacing: 20) {
                        header(doc)
                        actions(doc)
                        stateRow(doc)
                        aiCard(doc)
                        metaGrid(doc)
                        tagsSection(doc)
                        notesSection(doc)
                        abstractSection(doc)
                        deleteRow
                    }
                    .frame(maxWidth: compact ? .infinity : 880, alignment: .leading)
                    .padding(compact ? 18 : 28)
                } else {
                    Text("文献已删除")
                        .foregroundStyle(Ink.muted)
                        .padding(40)
                }
            }
            .background(Ink.bg0)
            .navigationTitle("文献详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $showShare) {
            ShareSheet(items: [store.pdfURL(id)])
        }
        .confirmationDialog("删除这篇文献？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                dismiss()
                store.delete([id])
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后可在底部提示中撤销。")
        }
    }

    private func header(_ doc: Doc) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                TypeBadge(type: doc.type)
                Text(doc.venue.isEmpty ? "未标注来源" : doc.venue)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Ink.cyan)
                    .lineLimit(1)
            }
            Text(doc.title)
                .font(Serif.font(compact ? 23 : 29, weight: .bold))
                .foregroundStyle(Ink.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(doc.authorLine.isEmpty ? "未知作者" : doc.authorLine)
                .font(.system(size: 13.5))
                .foregroundStyle(Ink.inkDim)
            HStack(spacing: 6) {
                ForEach(doc.topics, id: \.self) { t in
                    HStack(spacing: 5) {
                        Circle().fill(TopicMeta.color(t)).frame(width: 6, height: 6)
                        Text(t)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Ink.muted)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Ink.bg2, in: Capsule())
                    .overlay(Capsule().strokeBorder(Ink.line, lineWidth: 1))
                }
            }
        }
    }

    private func actions(_ doc: Doc) -> some View {
        FlowLayout(spacing: 10) {
            Button {
                onPDF(id, 1)
            } label: {
                Label("阅读 PDF", systemImage: "doc.richtext")
            }
            .buttonStyle(GoldButtonStyle())
            Button {
                onAI(id)
            } label: {
                Label(store.aiMeta[id] != nil ? "读重排版" : "AI 重排", systemImage: "sparkles")
            }
            .buttonStyle(CyanButtonStyle())
            Menu {
                Button {
                    Task { @MainActor in
                        await AIService.analyzeBatch(ids: [id], store: store)
                    }
                } label: {
                    Label(store.aiAnalyzing.contains(id) ? "识别中…" : "AI 识别（体裁/主题/关键词/中文摘要）", systemImage: "doc.text.magnifyingglass")
                }
                .disabled(store.aiAnalyzing.contains(id))
                Button {
                    onAI(id)
                } label: {
                    Label(store.aiMeta[id] != nil ? "重新生成重排版" : "AI 重排全文", systemImage: "sparkles")
                }
            } label: {
                Label("AI", systemImage: "sparkles")
            }
            .buttonStyle(QuietButtonStyle())
            Button {
                onEdit(id)
            } label: {
                Label("编辑", systemImage: "pencil")
            }
            .buttonStyle(QuietButtonStyle())
            Button {
                showShare = true
            } label: {
                Image(systemName: "square.and.arrow.up")
            }
            .buttonStyle(QuietButtonStyle())
            .accessibilityLabel("分享 PDF")
        }
    }

    private func stateRow(_ doc: Doc) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("阅读状态", selection: Binding(
                get: { doc.status },
                set: { new in store.update(id) { $0.status = new } }
            )) {
                ForEach(ReadStatus.allCases) { s in Text(s.label).tag(s.rawValue) }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: compact ? .infinity : 320)
            HStack(spacing: 3) {
                ForEach(1...5, id: \.self) { i in
                    Button {
                        store.update(id) { $0.rating = $0.rating == i ? 0 : i }
                    } label: {
                        Image(systemName: i <= doc.rating ? "star.fill" : "star")
                            .font(.title3)
                            .foregroundStyle(i <= doc.rating ? Ink.gold : Ink.faint)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("评分 \(i) 星")
                }
                Spacer()
                Button {
                    store.update(id) { $0.favorite.toggle() }
                } label: {
                    Image(systemName: doc.favorite ? "bookmark.fill" : "bookmark")
                        .font(.title3)
                        .foregroundStyle(doc.favorite ? Ink.gold : Ink.faint)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(doc.favorite ? "取消收藏" : "收藏")
            }
        }
    }

    private func aiCard(_ doc: Doc) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.system(size: 17))
                .foregroundStyle(Ink.cyan)
            VStack(alignment: .leading, spacing: 3) {
                if let meta = store.aiMeta[id] {
                    Text("重排缓存 · \(meta.model)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Ink.ink)
                    Text("\(meta.chunks) 段 · \(fmtDate(meta.createdDate)) · KaTeX 公式 · 阅读零 token")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Ink.muted)
                } else {
                    Text("尚未重排")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Ink.ink)
                    Text("AI 重排生成可阅读版本，公式与图版区分处理；仅重新生成消耗 token。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Ink.muted)
                }
            }
            Spacer()
            Button(store.aiMeta[id] != nil ? "读重排版" : "去重排") { onAI(id) }
                .buttonStyle(CyanButtonStyle())
        }
        .padding(14)
        .cardSurface()
    }

    private func metaGrid(_ doc: Doc) -> some View {
        let items: [(String, String)] = [
            ("年份", doc.year.map(String.init) ?? "—"),
            ("页数", "\(doc.pages)"),
            ("体裁", DocType(rawValue: doc.type)?.label ?? doc.type),
            ("文件", fmtBytes(store.fileSize(id))),
        ]
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: compact ? 2 : 4), spacing: 10) {
            ForEach(items, id: \.0) { k, v in
                VStack(alignment: .leading, spacing: 3) {
                    Text(k)
                        .font(.system(size: 10.5, weight: .semibold))
                        .tracking(1.2)
                        .foregroundStyle(Ink.faint)
                    Text(v)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Ink.inkDim)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Ink.bg2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Ink.line, lineWidth: 1))
            }
        }
    }

    private func tagsSection(_ doc: Doc) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle("标签")
            FlowLayout(spacing: 6) {
                ForEach(doc.tags, id: \.self) { tag in
                    HStack(spacing: 5) {
                        Text(tag)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Ink.inkDim)
                        Button {
                            store.update(id) { $0.tags.removeAll { $0 == tag } }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(Ink.faint)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("移除标签 \(tag)")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Ink.bg2, in: Capsule())
                    .overlay(Capsule().strokeBorder(Ink.lineStrong, lineWidth: 1))
                }
            }
            HStack(spacing: 8) {
                TextField("添加标签…", text: $newTag)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(Ink.ink)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Ink.bg2, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Ink.line, lineWidth: 1))
                    .onSubmit(addTag)
                Button("添加", action: addTag)
                    .buttonStyle(QuietButtonStyle())
                    .disabled(newTag.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func addTag() {
        let t = newTag.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        store.update(id) { if !$0.tags.contains(t) { $0.tags.append(t) } }
        newTag = ""
    }

    private func notesSection(_ doc: Doc) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle("笔记")
            TextEditor(text: Binding(
                get: { doc.notes },
                set: { new in store.update(id) { $0.notes = new } }
            ))
            .font(.system(size: 13.5))
            .foregroundStyle(Ink.ink)
            .scrollContentBackground(.hidden)
            .frame(minHeight: 110)
            .padding(10)
            .background(Ink.bg2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Ink.line, lineWidth: 1))
            Text("自动保存到本机")
                .font(.system(size: 10.5))
                .foregroundStyle(Ink.faint)
        }
    }

    private func abstractSection(_ doc: Doc) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle(doc.abstractZh == nil ? "摘要" : "中文摘要（AI）")
            if let zh = doc.abstractZh, !zh.isEmpty {
                Text(zh)
                    .font(.system(size: 13.5))
                    .lineSpacing(5)
                    .foregroundStyle(Ink.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Ink.goldSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Ink.gold.opacity(0.3), lineWidth: 1))
            }
            if doc.abstract.isEmpty {
                Text("暂无摘要，可在编辑中补充。")
                    .font(.system(size: 13))
                    .foregroundStyle(Ink.faint)
            } else {
                Text(doc.abstract)
                    .font(.system(size: 13.5))
                    .lineSpacing(5)
                    .foregroundStyle(Ink.inkDim)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Ink.goldSoft.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(alignment: .leading) {
                        UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 10)
                            .fill(Ink.goldDeep)
                            .frame(width: 3)
                    }
            }
        }
    }

    private var deleteRow: some View {
        Button {
            confirmDelete = true
        } label: {
            Label("删除这篇文献", systemImage: "trash")
        }
        .buttonStyle(QuietButtonStyle(tint: Ink.red))
        .padding(.top, 6)
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t)
            .font(.caption.weight(.semibold).smallCaps())
            .tracking(1.4)
            .foregroundStyle(Ink.faint)
    }
}