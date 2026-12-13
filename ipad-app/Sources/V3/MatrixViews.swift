import SwiftUI
import UIKit

/// 当前矩阵 / 比较的主题：侧栏聚焦的主题，否则第一个有文献的主题
@MainActor
func currentMatrixTopic(_ store: LibraryStore, _ router: ShellRouter) -> Topic? {
    if let t = store.knowledge.topic(router.focusTopic) { return t }
    return store.knowledge.topics.first { !store.docs(inTopic: $0.id).isEmpty } ?? store.knowledge.topics.first
}

/// 横向综述等正文里的「[简称]」渲染为引用 chip 样式
@MainActor
func citedText(_ raw: String) -> Text {
    var out = Text(verbatim: "")
    var rest = Substring(raw)
    while let open = rest.firstIndex(of: "["), let close = rest[open...].firstIndex(of: "]") {
        out = out + Text(verbatim: String(rest[..<open]))
            + CiteText.chip(String(rest[rest.index(after: open)..<close]), on: false, link: nil)
        rest = rest[rest.index(after: close)...]
    }
    return out + Text(verbatim: String(rest))
}

// MARK: - T-U8 iPad 文献矩阵

struct PadMatrixView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var hoverRow: String?
    @State private var addingDim = false
    @State private var exporting = false
    @State private var cellMenu: String?
    @State private var editing: (docId: String, dimKey: String, text: String)?
    @State private var freshDims: Set<String> = []
    @State private var shareURL: URL?

    var body: some View {
        GeometryReader { geo in
            let portrait = geo.size.height > geo.size.width
            let leading: CGFloat = portrait ? 24 : V3.Pad.contentLeading
            ZStack(alignment: .topLeading) {
                V3.canvas.ignoresSafeArea()
                if let topic = currentMatrixTopic(store, router), !store.docs(inTopic: topic.id).isEmpty {
                    content(topic: topic, portrait: portrait)
                        .padding(.leading, leading).padding(.trailing, portrait ? 24 : 28)
                } else {
                    emptyCard.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .ignoresSafeArea()
        .alert("Edit", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField("", text: Binding(get: { editing?.text ?? "" }, set: { editing?.text = $0 }))
            Button("Cancel", role: .cancel) { editing = nil }
            Button("Done") {
                if let e = editing, let t = currentMatrixTopic(store, router) {
                    store.editCell(topicId: t.id, docId: e.docId, dimKey: e.dimKey, value: e.text)
                    store.toast(String(localized: "Edit saved. Extracting again won't overwrite it."))
                }
                editing = nil
            }
        }
        .sheet(item: Binding(get: { shareURL.map(ShareItem.init) }, set: { shareURL = $0?.url })) { item in
            ShareSheet(items: [item.url])
        }
    }

    private func content(topic: Topic, portrait: Bool) -> some View {
        let sheet = store.matrixSheet(topic.id)
        let docs = store.docs(inTopic: topic.id)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    (Text("Matrix · ") + Text(topic.name).foregroundColor(topic.color)).font(.v3(22, weight: .semibold))
                    Text("AI extracts the same dimensions from every paper so you can compare them side by side. Every cell shows its source page.").font(.footnote).foregroundStyle(V3.label2)
                }
                Spacer()
                Button { addingDim = true } label: { Label("Add dimension", systemImage: "plus") }
                    .buttonStyle(V3ButtonStyle())
                    .v3Popover(isPresented: $addingDim) { AddDimensionPopover(topicId: topic.id, count: docs.count) { freshDims.insert($0) } }
                Button { exporting = true } label: { Label("Export", systemImage: "square.and.arrow.up") }
                    .buttonStyle(V3ButtonStyle())
                    .v3Popover(isPresented: $exporting) { exportMenu(sheet: sheet, docs: docs) }
            }
            .frame(minHeight: 50)
            .padding(.top, 46)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if AIService.currentToken == nil && docs.contains(where: { d in sheet.dimensions.contains { dim in !sheet.cells.contains { $0.key == "\(d.id)|\(dim.key)" } } }) {
                        AIKeyLine(action: String(localized: "Extraction of new dimensions (existing results stay available)"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16).padding(.vertical, 14)
                            .background(V3.cell, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .padding(.bottom, 12)
                    }
                    table(sheet: sheet, docs: docs, topicId: topic.id, firstWidth: portrait ? 180 : 220)
                    synthesis(sheet: sheet, count: docs.count, topicId: topic.id).padding(.top, 16)
                }
                .padding(.top, 8).padding(.bottom, 96)
            }
            .scrollIndicators(.hidden)
        }
        .onAppear { store.fillMatrix(topic.id); store.synthesize(topic.id) }
        .onChange(of: store.knowledge.matrices[topic.id]?.cells.count) { _, _ in store.synthesize(topic.id) }
    }

    // MARK: 表格（列宽均分，不横向滚动）

    private func table(sheet: MatrixSheet, docs: [Doc], topicId: String, firstWidth: CGFloat) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                headerCell(Text("Paper")).frame(width: firstWidth)
                ForEach(sheet.dimensions) { dim in
                    Divider()
                    headerCell(Text(dim.displayTitle), ai: true)
                        .frame(maxWidth: .infinity)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .background(V3.fill4)
            ForEach(Array(docs.enumerated()), id: \.element.id) { ri, doc in
                Divider()
                HStack(spacing: 0) {
                    HStack(alignment: .top, spacing: 10) {
                        DocThumb(doc: doc, width: 32)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(doc.short).font(.v3(13.5, weight: .bold))
                            Text(doc.title).font(.caption).lineSpacing(1.7).foregroundStyle(V3.label2).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        }
                    }
                    .padding(.horizontal, 14).padding(.top, 13).padding(.bottom, 14)
                    .frame(width: firstWidth, alignment: .topLeading)
                    ForEach(sheet.dimensions) { dim in
                        Divider()
                        cell(doc: doc, dim: dim, sheet: sheet, topicId: topicId, row: ri)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .background(hoverRow == doc.id ? V3.tintSoft : .clear)
                .contentShape(Rectangle())
                .onTapGesture { hoverRow = hoverRow == doc.id ? nil : doc.id }
            }
        }
        .background(V3.cell)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.06), radius: 1.5, y: 1)
    }

    private func headerCell(_ t: Text, ai: Bool = false) -> some View {
        HStack(spacing: 4) {
            t.font(.v3(12, weight: .semibold)).foregroundStyle(V3.label2)
            if ai { AITag() }
        }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .frame(minHeight: 44)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func cell(doc: Doc, dim: MatrixDimension, sheet: MatrixSheet, topicId: String, row: Int) -> some View {
        let key = "\(doc.id)|\(dim.key)"
        let c = sheet.cells.first { $0.key == key }
        Group {
            if store.matrixRun.running.contains(key) {
                Shimmer(lines: 2)
            } else if let err = store.matrixRun.failed[key], c == nil {
                HStack(spacing: 6) {
                    Text("Extraction failed").foregroundStyle(V3.red)
                    Button("Retry") { store.reextract(topicId: topicId, docId: doc.id, dimKey: dim.key) }.fontWeight(.semibold).foregroundStyle(V3.tint)
                        .v3TapArea(vertical: 14, horizontal: 8)
                }
                .font(.footnote)
                .accessibilityHint(err.localizedDescription)
            } else if let c {
                Button { cellMenu = key } label: {
                    (Text(c.displayValue) + (c.page.map { Text(" p.\($0)").font(.v3(11, weight: .semibold)).foregroundColor(V3.tint) } ?? Text(""))
                     + (c.edited == true ? Text(" Edited").font(.v3(10, weight: .bold)).foregroundColor(V3.orange) : Text("")))
                        .font(.v3(13.5)).lineSpacing(3).foregroundStyle(V3.label)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        // 整格可点（含内边距）
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, -14).padding(.vertical, -12)
                .v3Popover(isPresented: Binding(get: { cellMenu == key }, set: { if !$0 { cellMenu = nil } })) {
                    cellPopover(doc: doc, dim: dim, cell: c, topicId: topicId)
                }
                .modifier(FadeInCell(active: freshDims.contains(dim.key), delay: Double(row) * 0.18))
            } else {
                Text(" ")
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
    }

    /// G-21 单元格菜单
    private func cellPopover(doc: Doc, dim: MatrixDimension, cell: MatrixCell, topicId: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(doc.short) · \(dim.displayTitle)").font(.caption.weight(.semibold)).foregroundStyle(V3.label2)
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 4)
            Text(cell.displayValue).font(.v3(14.5)).lineSpacing(3).padding(.horizontal, 16).padding(.bottom, 8)
            Text(cellSource(doc: doc, cell: cell)).font(.caption).foregroundStyle(V3.label2).padding(.horizontal, 16).padding(.bottom, 6)
            Divider().padding(.vertical, 4)
            popRow("book", "View in source") { cellMenu = nil; router.read(doc.id, page: cell.page) }
            popRow("pencil", "Edit") {
                cellMenu = nil
                editing = (doc.id, dim.key, cell.value)
            }
            popRow("sparkles", "Extract again") { cellMenu = nil; store.reextract(topicId: topicId, docId: doc.id, dimKey: dim.key) }
        }
        .padding(.vertical, 6)
        .frame(width: 340)
        .presentationCompactAdaptation(.popover)
    }

    private func cellSource(doc: Doc, cell: MatrixCell) -> String {
        var s = String(localized: "Source: \(doc.short)")
        if let p = cell.page { s += String(localized: " p. \(p)") }
        s += cell.edited == true ? String(localized: " · Edited by hand (re-extracting won't overwrite it)") : String(localized: " · Extracted by AI")
        return s
    }

    // MARK: 横向综述

    private func synthesis(sheet: MatrixSheet, count: Int, topicId: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                AIBadge(text: "Synthesis")
                Text("Based on the \(count) papers above, with no outside opinions").font(.caption).foregroundStyle(V3.label2)
            }
            if store.matrixRun.synthesizing.contains(topicId) {
                Shimmer(lines: 3)
            } else if let t = sheet.synthesis {
                citedText(t).font(.subheadline).lineSpacing(6).v3CiteChips()
            } else if let err = store.matrixRun.synthesisFailed[topicId] {
                AIFailLine(action: String(localized: "Synthesis generation"), message: err.localizedDescription) { store.synthesize(topicId) }
            } else if AIService.currentToken == nil {
                AIKeyLine(action: String(localized: "Cross-paper synthesis"))
            } else {
                Shimmer(lines: 3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18).padding(.vertical, 16)
        .background(V3.cell, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: G-20 导出

    private func exportMenu(sheet: MatrixSheet, docs: [Doc]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            popRow("tablecells", "Copy as Markdown table") {
                exporting = false
                UIPasteboard.general.string = LibraryStore.markdown(sheet: sheet, docs: docs)
                store.toast(String(localized: "Markdown table copied (with page numbers)"))
            }
            popRow("doc", "Export CSV file") {
                exporting = false
                shareURL = writeTemp(LibraryStore.csv(sheet: sheet, docs: docs), ext: "csv")
            }
            Divider().padding(.vertical, 4)
            popRow("square.and.arrow.up", "Share…") {
                exporting = false
                shareURL = writeTemp(LibraryStore.markdown(sheet: sheet, docs: docs), ext: "md")
            }
        }
        .padding(.vertical, 6)
        .frame(width: 260)
        .presentationCompactAdaptation(.popover)
    }

    private func writeTemp(_ text: String, ext: String) -> URL? {
        let name = (currentMatrixTopic(store, router)?.name ?? "matrix").replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).\(ext)")
        try? Data(text.utf8).write(to: url)
        return url
    }

    private func popRow(_ icon: String, _ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.v3(18, upTo: .xxLarge)).foregroundStyle(V3.label2).frame(width: 22)
                Text(title).foregroundStyle(V3.label)
                Spacer()
            }
            .font(.v3(15))
            .padding(.horizontal, 16).frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var emptyCard: some View {
        V3EmptyCard(icon: "tablecells", title: "No papers in this topic yet", message: "Once papers are filed into a topic, AI extracts the same dimensions from each so you can compare them.") {
            Button {
                router.go(.atlas)
                router.inboxOpen = true
            } label: { Label("Go to Inbox", systemImage: "tray") }
                .buttonStyle(V3ButtonStyle(filled: true))
        }
    }
}

/// 新列按行依次淡入（每行间隔 0.18 秒）；「减少动态效果」时直接出现
struct FadeInCell: ViewModifier {
    var active: Bool
    var delay: Double
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content
            .opacity(!active || shown || reduceMotion ? 1 : 0)
            .background(!active || shown || reduceMotion ? Color.clear : V3.tintSoft)
            .onAppear {
                guard active else { return }
                withAnimation(.easeOut(duration: 0.5).delay(delay)) { shown = true }
            }
    }
}

/// G-19 添加维度
struct AddDimensionPopover: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let topicId: String
    let count: Int
    var onAdded: (String) -> Void
    @State private var draft = ""
    static let suggestions = [String(localized: "Sample period"), String(localized: "Asset class"), String(localized: "Data frequency"), String(localized: "Key assumptions"), String(localized: "Open-source code")]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Add dimension").font(.caption.weight(.semibold)).foregroundStyle(V3.label2).padding(.top, 8).padding(.bottom, 4)
            TextField("For example: sample period, asset class, open-source code", text: $draft)
                .font(.v3(16))
                .padding(.horizontal, 12).frame(minHeight: 44)
                .background(V3.fill3, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            FlowLayout(spacing: 6) {
                ForEach(Self.suggestions, id: \.self) { s in
                    V3Chip(on: draft == s, action: { draft = s }) { Text(s) }
                }
            }
            .padding(.top, 10).padding(.bottom, 4)
            Text("AI will extract this from each of the \(count) papers in this topic, with the source page in every cell. Results are cached, so no tokens are used twice.")
                .font(.caption).foregroundStyle(V3.label2).padding(.vertical, 8)
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(V3ButtonStyle())
                Button("Add") {
                    let name = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    store.addDimension(name, topicId: topicId)
                    if let dim = store.matrixSheet(topicId).dimensions.first(where: { $0.title == name }) { onAdded(dim.key) }
                    dismiss()
                }
                .buttonStyle(V3ButtonStyle(filled: true))
                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                .opacity(draft.trimmingCharacters(in: .whitespaces).isEmpty ? 0.4 : 1)
            }
            .padding(.bottom, 8)
        }
        .padding(.horizontal, 14)
        .frame(width: 380)
        .presentationCompactAdaptation(.popover)
    }
}

struct ShareItem: Identifiable {
    let url: URL
    var id: String { url.path }
}

// MARK: - T-U9 iPhone 比较

struct PhoneCompareView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
    @State private var dimKey = "method"
    @State private var picking = false

    var body: some View {
        let topic = currentMatrixTopic(store, router)
        let docs = topic.map { store.docs(inTopic: $0.id) } ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Button { picking = true } label: {
                        HStack(spacing: 4) {
                            Text("\(topic?.name ?? "") · \(docs.count) papers").foregroundStyle(V3.label2)
                            Image(systemName: "chevron.down").foregroundStyle(V3.tint)
                        }
                        .font(.footnote)
                        .v3TapArea(vertical: 13)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Choose a topic to compare")
                    .v3Popover(isPresented: $picking) {
                        TopicPickerContent(title: "Choose a topic to compare", current: topic?.id, allowNew: false) { router.focusTopic = $0 }
                            .environment(store)
                    }
                    Text("Compare").font(.v3(34, weight: .bold)).padding(.top, 2).padding(.bottom, 3)
                }
                .padding(.horizontal, 20)
                if let topic, !docs.isEmpty {
                    let sheet = store.matrixSheet(topic.id)
                    Picker("Dimension", selection: $dimKey) {
                        ForEach(sheet.dimensions.prefix(3)) { Text($0.displayTitle).tag($0.key) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    ForEach(docs) { d in compareCard(d, sheet: sheet) }
                    oneLiner(sheet: sheet, topicId: topic.id)
                } else {
                    Text("No papers in this topic yet").font(.subheadline).foregroundStyle(V3.label2)
                        .frame(maxWidth: .infinity).padding(.vertical, 80)
                }
            }
            .padding(.top, 58).padding(.bottom, 110)
            .containerRelativeFrame(.horizontal)
        }
        .scrollIndicators(.hidden)
        .background(V3.canvas.ignoresSafeArea())
        .ignoresSafeArea(edges: .top)
        .onAppear { if let t = topic { store.fillMatrix(t.id); store.compareOneLiner(t.id, dimKey: dimKey) } }
        .onChange(of: dimKey) { _, k in if let t = topic { store.compareOneLiner(t.id, dimKey: k) } }
        .onChange(of: topic.map { store.knowledge.matrices[$0.id]?.cells.count ?? 0 }) { _, _ in
            if let t = topic { store.compareOneLiner(t.id, dimKey: dimKey) }
        }
    }

    private func compareCard(_ d: Doc, sheet: MatrixSheet) -> some View {
        let key = "\(d.id)|\(dimKey)"
        let c = sheet.cells.first { $0.key == key }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                DocThumb(doc: d, width: 30)
                Text(d.short).font(.subheadline.weight(.semibold))
                Spacer()
                AITag()
            }
            if store.matrixRun.running.contains(key) || (c == nil && AIService.currentToken != nil && store.matrixRun.failed[key] == nil) {
                Shimmer(lines: 2)
            } else if let c {
                (Text(c.displayValue) + (c.page.map { Text(" p.\($0)").font(.caption).foregroundColor(V3.tint) } ?? Text("")))
                    .font(.subheadline).lineSpacing(5)
            } else if AIService.currentToken == nil {
                AIKeyLine(action: String(localized: "Dimension extraction"))
            } else {
                AIFailLine(action: String(localized: "Extraction"), message: store.matrixRun.failed[key]?.localizedDescription ?? "") {
                    if let t = currentMatrixTopic(store, router) { store.reextract(topicId: t.id, docId: d.id, dimKey: dimKey) }
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background(V3.cell, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, 16).padding(.bottom, 10)
    }

    @ViewBuilder
    private func oneLiner(sheet: MatrixSheet, topicId: String) -> some View {
        let text = sheet.oneLiners?[dimKey]
        if text != nil || store.matrixRun.comparing.contains("\(topicId)|\(dimKey)") {
            VStack(alignment: .leading, spacing: 6) {
                Label("Comparison in one line", systemImage: "sparkles").font(.footnote.weight(.semibold)).foregroundStyle(V3.tint)
                if let text { Text(text).font(.subheadline) } else { Shimmer(lines: 1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.vertical, 14)
            .background(V3.tintSoft, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.horizontal, 16).padding(.bottom, 10)
        }
    }
}
