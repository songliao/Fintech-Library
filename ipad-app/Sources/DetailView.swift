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
                    Text("This paper was deleted")
                        .foregroundStyle(Ink.muted)
                        .padding(40)
                }
            }
            .background(Ink.bg0)
            .navigationTitle("Paper details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showShare = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share PDF")
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $showShare) {
            ShareSheet(items: [store.pdfURL(id)])
        }
        .confirmationDialog("Delete this paper?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                dismiss()
                store.delete([id])
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You can undo this from the message at the bottom.")
        }
    }

    private func header(_ doc: Doc) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                TypeBadge(type: doc.type)
                Text(doc.venue.isEmpty ? String(localized: "No source listed") : doc.venue)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Ink.cyan)
                    .lineLimit(1)
            }
            Text(doc.title)
                .font(Serif.font(compact ? 23 : 29, weight: .bold))
                .foregroundStyle(Ink.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(doc.authorLine.isEmpty ? String(localized: "Unknown author") : doc.authorLine)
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
                    .accessibilityLabel("Research topic \(t)")
                    .accessibilityHint("Show papers on the same topic")
                }
            }
        }
    }

    private func actions(_ doc: Doc) -> some View {
        FlowLayout(spacing: 10) {
            Button {
                onPDF(id, 1)
            } label: {
                Label("Read PDF", systemImage: "doc.richtext")
            }
            .buttonStyle(DetailActionStyle(kind: .primary))
            Button {
                Task { @MainActor in
                    await AIService.analyzeBatch(ids: [id], store: store)
                }
            } label: {
                Label(store.aiAnalyzing.contains(id) ? "AI librarian is working…" : "AI librarian",
                      systemImage: "doc.text.magnifyingglass")
            }
            .buttonStyle(DetailActionStyle(kind: .accent))
            .disabled(store.aiAnalyzing.contains(id))
            Button {
                onReflow(id)
            } label: {
                Label("AI reflow", systemImage: "sparkles")
            }
            .buttonStyle(DetailActionStyle())
            if store.aiMeta[id] != nil {
                Button {
                    onAI(id)
                } label: {
                    Label(store.aiMeta[id]?.model == "web-import" ? "Read article" : "Read reflowed version",
                          systemImage: "book")
                }
                .buttonStyle(DetailActionStyle())
            }
            if let raw = doc.sourceURL, !raw.isEmpty,
               let url = URL(string: raw), url.scheme?.hasPrefix("http") == true {
                Link(destination: url) {
                    Label("Open original", systemImage: "safari")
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
                    Label(doc.readState == .read ? "Mark as unfinished" : "Mark as finished",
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
                .accessibilityLabel(doc.favorite ? "Remove from favorites" : "Add to favorites")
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
                    Text(webImport ? "Web page · Saved offline" : "Reflow cache · \(meta.model)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Ink.ink)
                    Text(webImport
                         ? "\(meta.chars) characters · \(fmtDate(meta.createdDate)) · Images saved on device"
                         : "\(meta.chunks) segments · \(fmtDate(meta.createdDate)) · KaTeX math · Only the latest version is kept")
                        .font(.caption)
                        .foregroundStyle(Ink.muted)
                } else {
                    Text("Not reflowed yet")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Ink.ink)
                    Text("Use “AI Reflow” above to generate a readable version. Reading a cached version uses no tokens.")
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
            (String(localized: "Year"), doc.year.map(String.init) ?? "—"),
            (String(localized: "Published"), doc.publishedDate ?? "—"),
            (String(localized: "Pages"), "\(doc.pages)"),
            (String(localized: "Document type"), DocType(rawValue: doc.type)?.label ?? doc.type),
            ("DOI", doc.doi ?? "—"),
            (String(localized: "Publisher"), doc.publisher ?? "—"),
            (String(localized: "Source"), source.isEmpty ? "—" : source),
            (String(localized: "File"), fmtBytes(store.fileSize(id))),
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
            sectionTitle(String(localized: "Tags"))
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
                            Label("Remove tag", systemImage: "trash")
                        }
                    }
                    .accessibilityLabel("Tag \(tag)")
                    .accessibilityHint("Show papers with the same tag. Touch and hold to remove.")
                }
            }
            Text("Tap a tag or topic to filter similar papers. Touch and hold a tag to remove it.")
                .font(.caption2)
                .foregroundStyle(Ink.faint)
            HStack(spacing: 8) {
                TextField("Add tag…", text: $newTag)
                    .textFieldStyle(.plain)
                    .font(.subheadline)
                    .foregroundStyle(Ink.ink)
                    .padding(.horizontal, 12)
                    .frame(minHeight: Design.minTap)
                    .background(Ink.bg2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .onSubmit(addTag)
                Button("Add", action: addTag)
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
            sectionTitle(String(localized: "Notes"))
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
            Text("Saved automatically on this device")
                .font(.caption2)
                .foregroundStyle(Ink.faint)
        }
    }

    private func abstractSection(_ doc: Doc) -> some View {
        let translatedAbstract = doc.abstractZh?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let originalAbstract = doc.abstract.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                sectionTitle(String(localized: "AI research · Main points and findings"))
                Spacer(minLength: 8)
                Button {
                    Task { @MainActor in
                        researching = true
                        defer { researching = false }
                        do {
                            try await AIService.researchBrief(id: id, store: store)
                            store.toast(String(localized: "AI research finished: main points and findings updated"), kind: .success)
                        } catch {
                            store.toast(String(localized: "AI research failed: \(error.localizedDescription)"), kind: .danger)
                        }
                    }
                } label: {
                    Label(researching ? "Summarizing…" : "Summarize again", systemImage: "arrow.clockwise")
                        .font(.caption)
                        .foregroundStyle(Ink.gold)
                }
                .buttonStyle(.plain)
                .frame(minHeight: Design.minTap)
                .disabled(researching)
                .accessibilityLabel("Re-run AI research")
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
                Text("No summary yet. Tap “Summarize again” to have AI research generate the main points and findings.")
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
            Label("Delete this paper", systemImage: "trash")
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
