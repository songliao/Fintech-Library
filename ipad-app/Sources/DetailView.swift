import SwiftUI

/// 详情页 chip 跳转的筛选维度
enum DetailFilterKind {
    case topic, tag
}

struct DetailView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSize
    let id: String
    var onPDF: (String, Int) -> Void
    var onAI: (String) -> Void
    var onReflow: (String) -> Void
    /// 点标签 / 研究主题 → 回到书库筛选同类文献
    var onFilter: (DetailFilterKind, String) -> Void

    @State private var newTag = ""
    @State private var showShare = false
    @State private var confirmDelete = false
    @State private var researching = false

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
                    Button {
                        showShare = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("分享 PDF")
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
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Ink.cyan)
                    .lineLimit(1)
            }
            Text(doc.title)
                .font(Serif.font(compact ? 23 : 29, weight: .bold))
                .foregroundStyle(Ink.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(doc.authorLine.isEmpty ? "未知作者" : doc.authorLine)
                .font(.subheadline)
                .foregroundStyle(Ink.inkDim)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: compact ? 132 : 148), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(doc.topics, id: \.self) { t in
                    Button {
                        onFilter(.topic, t)
                    } label: {
                        DetailChip(text: t, tint: TopicMeta.color(t), fill: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("研究主题 \(t)")
                    .accessibilityHint("筛选同主题文献")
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
            .buttonStyle(DetailActionStyle(kind: .primary))
            Button {
                Task { @MainActor in
                    await AIService.analyzeBatch(ids: [id], store: store)
                }
            } label: {
                Label(store.aiAnalyzing.contains(id) ? "AI文献管理员识别中…" : "AI文献管理员",
                      systemImage: "doc.text.magnifyingglass")
            }
            .buttonStyle(DetailActionStyle(kind: .accent))
            .disabled(store.aiAnalyzing.contains(id))
            Button {
                onReflow(id)
            } label: {
                Label("AI重排", systemImage: "sparkles")
            }
            .buttonStyle(DetailActionStyle())
            if store.aiMeta[id] != nil {
                Button {
                    onAI(id)
                } label: {
                    Label(store.aiMeta[id]?.model == "web-import" ? "阅读正文" : "读重排版",
                          systemImage: "book")
                }
                .buttonStyle(DetailActionStyle())
            }
            if let raw = doc.sourceURL, !raw.isEmpty,
               let url = URL(string: raw), url.scheme?.hasPrefix("http") == true {
                Link(destination: url) {
                    Label("打开原文", systemImage: "safari")
                }
                .buttonStyle(DetailActionStyle())
            }
        }
    }

    private func stateRow(_ doc: Doc) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                StatusDot(status: doc.readState.rawValue)
                Spacer()
                Button {
                    store.setRead(id, doc.readState != .read)
                } label: {
                    Label(doc.readState == .read ? "取消已读" : "标记已读",
                          systemImage: doc.readState == .read ? "checkmark.circle.fill" : "checkmark.circle")
                }
                .buttonStyle(DetailActionStyle())
            }
            ReadingProgress(doc: doc)
                .frame(maxWidth: compact ? .infinity : 320)
            HStack {
                Spacer()
                Button {
                    store.update(id) { $0.favorite.toggle() }
                } label: {
                    Image(systemName: doc.favorite ? "bookmark.fill" : "bookmark")
                        .font(.title3)
                        .foregroundStyle(doc.favorite ? Ink.gold : Ink.faint)
                        .frame(width: Design.minTap, height: Design.minTap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(doc.favorite ? "取消收藏" : "收藏")
            }
        }
    }

    private func aiCard(_ doc: Doc) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.body)
                .foregroundStyle(Ink.cyan)
            VStack(alignment: .leading, spacing: 3) {
                if let meta = store.aiMeta[id] {
                    let webImport = meta.model == "web-import"
                    Text(webImport ? "网页原文 · 已离线保存" : "重排缓存 · \(meta.model)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Ink.ink)
                    Text(webImport
                         ? "\(meta.chars) 字 · \(fmtDate(meta.createdDate)) · 图片已存入本机"
                         : "\(meta.chunks) 段 · \(fmtDate(meta.createdDate)) · KaTeX 公式 · 仅保留最新版本")
                        .font(.caption)
                        .foregroundStyle(Ink.muted)
                } else {
                    Text("尚未重排")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Ink.ink)
                    Text("使用上方「AI重排」生成可阅读版本；阅读已有缓存不消耗 token。")
                        .font(.caption)
                        .foregroundStyle(Ink.muted)
                }
            }
            Spacer()
        }
        .padding(14)
        .cardSurface()
    }

    private func metaGrid(_ doc: Doc) -> some View {
        let source = [doc.venue, doc.sourceURL ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        let items: [(String, String)] = [
            ("年份", doc.year.map(String.init) ?? "—"),
            ("出版日期", doc.publishedDate ?? "—"),
            ("页数", "\(doc.pages)"),
            ("体裁", DocType(rawValue: doc.type)?.label ?? doc.type),
            ("DOI", doc.doi ?? "—"),
            ("出版方", doc.publisher ?? "—"),
            ("来源", source.isEmpty ? "—" : source),
            ("文件", fmtBytes(store.fileSize(id))),
        ]
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: compact ? 2 : 4), spacing: 10) {
            ForEach(items, id: \.0) { k, v in
                VStack(alignment: .leading, spacing: 3) {
                    Text(k)
                        .font(.caption2.weight(.semibold))
                        .tracking(0.8)
                        .foregroundStyle(Ink.faint)
                    Text(v)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Ink.inkDim)
                        .lineLimit(2)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Ink.bg2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    private func tagsSection(_ doc: Doc) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle("标签")
            FlowLayout(spacing: 8) {
                ForEach(doc.tags, id: \.self) { tag in
                    Button {
                        onFilter(.tag, tag)
                    } label: {
                        DetailChip(text: tag, tint: Ink.gold, icon: "number", fill: false)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) {
                            store.update(id) { $0.tags.removeAll { $0 == tag } }
                        } label: {
                            Label("移除标签", systemImage: "trash")
                        }
                    }
                    .accessibilityLabel("标签 \(tag)")
                    .accessibilityHint("筛选同标签文献，长按可移除")
                }
            }
            Text("点按标签或研究主题可筛选同类文献；长按标签可移除。")
                .font(.caption2)
                .foregroundStyle(Ink.faint)
            HStack(spacing: 8) {
                TextField("添加标签…", text: $newTag)
                    .textFieldStyle(.plain)
                    .font(.subheadline)
                    .foregroundStyle(Ink.ink)
                    .padding(.horizontal, 12)
                    .frame(minHeight: Design.minTap)
                    .background(Ink.bg2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .onSubmit(addTag)
                Button("添加", action: addTag)
                    .buttonStyle(DetailActionStyle())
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
            .font(.subheadline)
            .foregroundStyle(Ink.ink)
            .scrollContentBackground(.hidden)
            .frame(minHeight: 110)
            .padding(10)
            .background(Ink.bg2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text("自动保存到本机")
                .font(.caption2)
                .foregroundStyle(Ink.faint)
        }
    }

    private func abstractSection(_ doc: Doc) -> some View {
        let translatedAbstract = doc.abstractZh?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let originalAbstract = doc.abstract.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                sectionTitle("AI投研 · 主要内容与结论")
                Spacer(minLength: 8)
                Button {
                    Task { @MainActor in
                        researching = true
                        defer { researching = false }
                        do {
                            try await AIService.researchBrief(id: id, store: store)
                            store.toast("AI投研已完成：主要内容与核心结论已更新", kind: .success)
                        } catch {
                            store.toast("AI投研归纳失败：\(error.localizedDescription)", kind: .danger)
                        }
                    }
                } label: {
                    Label(researching ? "归纳中…" : "重新归纳", systemImage: "arrow.clockwise")
                        .font(.caption)
                        .foregroundStyle(Ink.gold)
                }
                .buttonStyle(.plain)
                .frame(minHeight: Design.minTap)
                .disabled(researching)
                .accessibilityLabel("AI投研重新归纳")
            }
            if !translatedAbstract.isEmpty {
                Text(translatedAbstract)
                    .font(.subheadline)
                    .lineSpacing(4)
                    .foregroundStyle(Ink.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Ink.goldSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            if originalAbstract.isEmpty && translatedAbstract.isEmpty {
                Text("暂无归纳，点「重新归纳」由 AI投研生成主要内容与结论。")
                    .font(.subheadline)
                    .foregroundStyle(Ink.faint)
            } else if !originalAbstract.isEmpty {
                Text(originalAbstract)
                    .font(.subheadline)
                    .lineSpacing(4)
                    .foregroundStyle(Ink.inkDim)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Ink.bg1, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    private var deleteRow: some View {
        Button {
            confirmDelete = true
        } label: {
            Label("删除这篇文献", systemImage: "trash")
        }
        .buttonStyle(DetailActionStyle(kind: .danger))
        .padding(.top, 6)
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t)
            .font(.caption.weight(.semibold).smallCaps())
            .tracking(1.4)
            .foregroundStyle(Ink.faint)
    }
}

// MARK: - 详情页圆角矩形 chip

/// 标签与研究主题统一用圆角矩形承载，右侧箭头提示「可前往筛选」。
private struct DetailChip: View {
    let text: String
    let tint: Color
    var icon: String? = nil
    var fill: Bool = false

    var body: some View {
        HStack(spacing: 7) {
            if let icon {
                Image(systemName: icon)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(tint)
            } else {
                Circle().fill(tint).frame(width: 7, height: 7)
            }
            Text(text)
                .font(.caption.weight(.medium))
                .foregroundStyle(Ink.ink)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
            if fill { Spacer(minLength: 3) }
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Ink.faint)
        }
        .padding(.horizontal, 11)
        .frame(minWidth: 0, maxWidth: fill ? .infinity : nil, minHeight: Design.minTap, alignment: .leading)
        .background(Ink.bg3, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(tint.opacity(0.32), lineWidth: 0.75)
        )
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

// MARK: - 详情页操作按钮（无玻璃材质）

private enum DetailActionKind { case primary, accent, quiet, danger }

/// 详情页在 sheet 里，不再叠加 Liquid Glass；统一为轻填充 + 细描边的圆角矩形。
private struct DetailActionStyle: ButtonStyle {
    var kind: DetailActionKind = .quiet

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 16)
            .frame(minHeight: Design.minTap)
            .background(background, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(kind == .primary ? Color.clear : Ink.lineStrong.opacity(0.55), lineWidth: 0.5)
            )
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private var foreground: Color {
        switch kind {
        case .primary: return .white
        case .accent: return Ink.cyan
        case .quiet: return Ink.inkDim
        case .danger: return Ink.red
        }
    }

    private var background: Color {
        switch kind {
        case .primary: return Ink.goldFill
        case .accent: return Ink.cyan.opacity(0.12)
        case .quiet: return Ink.bg3
        case .danger: return Ink.bg3
        }
    }
}
