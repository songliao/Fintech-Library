import SwiftUI
import UIKit

/// 当前矩阵 / 比较的主题：侧栏聚焦的主题，否则第一个有文献的主题
@MainActor
func currentMatrixTopic(_ store: LibraryStore, _ router: ShellRouter) -> Topic? {
    if let t = store.knowledge.topic(router.focusTopic) { return t }
    return store.knowledge.topics.first { !store.docs(inTopic: $0.id).isEmpty } ?? store.knowledge.topics.first
}

/// 横向综述等正文里的「[简称]」渲染为引用 chip 样式
func citedText(_ raw: String) -> Text {
    var out = Text("")
    var rest = Substring(raw)
    while let open = rest.firstIndex(of: "["), let close = rest[open...].firstIndex(of: "]") {
        out = out + Text(String(rest[..<open]))
        let label = String(rest[rest.index(after: open)..<close])
        out = out + Text(" \(label) ").font(.system(size: 12, weight: .bold)).foregroundColor(V3.tint)
            .underline(false)
        rest = rest[rest.index(after: close)...]
    }
    return out + Text(String(rest))
}

// MARK: - T-U8 iPad 文献矩阵

struct PadMatrixView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ShellRouter.self) private var router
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
        .alert("编辑", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField("", text: Binding(get: { editing?.text ?? "" }, set: { editing?.text = $0 }))
            Button("取消", role: .cancel) { editing = nil }
            Button("完成") {
                if let e = editing, let t = currentMatrixTopic(store, router) {
                    store.editCell(topicId: t.id, docId: e.docId, dimKey: e.dimKey, value: e.text)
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
                    (Text("文献矩阵 · ") + Text(topic.name).foregroundColor(topic.color)).font(.system(size: 22, weight: .semibold))
                    Text("AI 从每篇文献抽取同一组维度，便于横向比较；每格都带原文页码").font(.footnote).foregroundStyle(V3.label2)
                }
                Spacer()
                Button { addingDim = true } label: { Label("添加维度", systemImage: "plus") }
                    .buttonStyle(V3ButtonStyle())
                    .popover(isPresented: $addingDim) { AddDimensionPopover(topicId: topic.id, count: docs.count) { freshDims.insert($0) } }
                Button { exporting = true } label: { Label("导出", systemImage: "square.and.arrow.up") }
                    .buttonStyle(V3ButtonStyle())
                    .popover(isPresented: $exporting) { exportMenu(sheet: sheet, docs: docs) }
            }
            .frame(height: 50)
            .padding(.top, 46)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if AIService.currentToken == nil && docs.contains(where: { d in sheet.dimensions.contains { dim in !sheet.cells.contains { $0.key == "\(d.id)|\(dim.key)" } } }) {
                        AIKeyLine(action: String(localized: "抽取新维度；已有结果可以正常查看"))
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
                headerCell(Text("文献")).frame(width: firstWidth)
                ForEach(sheet.dimensions) { dim in
                    Divider()
                    headerCell(Text(dim.title) + Text(" ") + Text("AI").font(.system(size: 10, weight: .bold)).foregroundColor(V3.aiText))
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
                        VStack(alignment: .leading, spacing: 2) {
                            Text(doc.short).font(.system(size: 13.5, weight: .bold))
                            Text(doc.title).font(.caption).foregroundStyle(V3.label2).lineLimit(2)
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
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

    private func headerCell(_ t: Text) -> some View {
        t.font(.system(size: 12, weight: .semibold)).foregroundStyle(V3.label2)
            .padding(.horizontal, 14).padding(.vertical, 12)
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
                    Text("抽取失败").foregroundStyle(V3.red)
                    Button("重试") { store.reextract(topicId: topicId, docId: doc.id, dimKey: dim.key) }.fontWeight(.semibold).foregroundStyle(V3.tint)
                }
                .font(.footnote)
                .accessibilityHint(err.localizedDescription)
            } else if let c {
                Button { cellMenu = key } label: {
                    (Text(c.value) + (c.page.map { Text(" p.\($0)").font(.system(size: 11, weight: .semibold)).foregroundColor(V3.tint) } ?? Text(""))
                     + (c.edited == true ? Text(" 已改").font(.system(size: 10, weight: .bold)).foregroundColor(V3.orange) : Text("")))
                        .font(.system(size: 13.5)).lineSpacing(3).foregroundStyle(V3.label)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .popover(isPresented: Binding(get: { cellMenu == key }, set: { if !$0 { cellMenu = nil } })) {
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
            Text("\(doc.short) · \(dim.title)").font(.caption.weight(.semibold)).foregroundStyle(V3.label2)
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 4)
            Text(cell.value).font(.system(size: 14.5)).lineSpacing(3).padding(.horizontal, 16).padding(.bottom, 8)
            Text(cellSource(doc: doc, cell: cell)).font(.caption).foregroundStyle(V3.label2).padding(.horizontal, 16).padding(.bottom, 6)
            Divider().padding(.vertical, 4)
            popRow("book", "在原文中查看") { cellMenu = nil; router.read(doc.id, page: cell.page) }
            popRow("pencil", "编辑") {
                cellMenu = nil
                editing = (doc.id, dim.key, cell.value)
            }
            popRow("sparkles", "重新抽取") { cellMenu = nil; store.reextract(topicId: topicId, docId: doc.id, dimKey: dim.key) }
        }
        .padding(.vertical, 6)
        .frame(width: 340)
        .presentationCompactAdaptation(.popover)
    }

    private func cellSource(doc: Doc, cell: MatrixCell) -> String {
        var s = String(localized: "来源：\(doc.short)")
        if let p = cell.page { s += String(localized: " 第 \(p) 页") }
        s += cell.edited == true ? String(localized: " · 已手动修改（重新抽取不会覆盖）") : String(localized: " · AI 抽取")
        return s
    }

    // MARK: 横向综述

    private func synthesis(sheet: MatrixSheet, count: Int, topicId: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                AIBadge(text: "横向综述")
                Text("基于上表 \(count) 篇，不引入外部观点").font(.caption).foregroundStyle(V3.label2)
            }
            if store.matrixRun.synthesizing.contains(topicId) {
                Shimmer(lines: 3)
            } else if let t = sheet.synthesis {
                citedText(t).font(.subheadline).lineSpacing(5)
            } else if let err = store.matrixRun.synthesisFailed[topicId] {
                AIFailLine(action: String(localized: "综述生成"), message: err.localizedDescription) { store.synthesize(topicId) }
            } else if AIService.currentToken == nil {
                AIKeyLine(action: String(localized: "生成横向综述"))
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
            popRow("tablecells", "拷贝为 Markdown 表格") {
                exporting = false
                UIPasteboard.general.string = LibraryStore.markdown(sheet: sheet, docs: docs)
                store.toast(String(localized: "已拷贝 Markdown 表格（含页码）"))
            }
            popRow("doc", "导出 CSV 文件") {
                exporting = false
                shareURL = writeTemp(LibraryStore.csv(sheet: sheet, docs: docs), ext: "csv")
            }
            Divider().padding(.vertical, 4)
            popRow("square.and.arrow.up", "分享…") {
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
                Image(systemName: icon).font(.system(size: 18)).foregroundStyle(V3.label2).frame(width: 22)
                Text(title).foregroundStyle(V3.label)
                Spacer()
            }
            .font(.system(size: 15))
            .padding(.horizontal, 16).frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var emptyCard: some View {
        V3EmptyCard(icon: "tablecells", title: "这个主题还没有文献", message: "文献归入主题后，AI 会按统一维度抽取，方便横向比较。") {
            Button {
                router.go(.atlas)
                router.inboxOpen = true
            } label: { Label("去整理", systemImage: "tray") }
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
    static let suggestions = ["样本区间", "资产类别", "数据频率", "主要假设", "是否开源代码"]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("添加维度").font(.caption.weight(.semibold)).foregroundStyle(V3.label2).padding(.top, 8).padding(.bottom, 4)
            TextField("例如：样本区间、资产类别、是否开源代码", text: $draft)
                .font(.system(size: 16))
                .padding(.horizontal, 12).frame(height: 44)
                .background(V3.fill3, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(Self.suggestions, id: \.self) { s in
                        V3Chip(on: draft == s, action: { draft = s }) { Text(s) }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .padding(.top, 10).padding(.bottom, 4)
            Text("AI 会为本主题的 \(count) 篇文献逐一抽取，每格附原文页码；结果缓存，不重复消耗 token。")
                .font(.caption).foregroundStyle(V3.label2).padding(.vertical, 8)
            HStack(spacing: 8) {
                Spacer()
                Button("取消") { dismiss() }.buttonStyle(V3ButtonStyle())
                Button("添加") {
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
                            Text("\(topic?.name ?? "") · \(docs.count) 篇").foregroundStyle(V3.label2)
                            Image(systemName: "chevron.down").foregroundStyle(V3.tint)
                        }
                        .font(.footnote)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("比较哪个主题")
                    .popover(isPresented: $picking) {
                        TopicPickerContent(title: "比较哪个主题", current: topic?.id, allowNew: false) { router.focusTopic = $0 }
                            .environment(store)
                    }
                    Text("比较").font(.system(size: 34, weight: .bold))
                }
                .padding(.horizontal, 20)
                if let topic, !docs.isEmpty {
                    let sheet = store.matrixSheet(topic.id)
                    Picker("维度", selection: $dimKey) {
                        ForEach(sheet.dimensions.prefix(3)) { Text($0.title).tag($0.key) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    ForEach(docs) { d in compareCard(d, sheet: sheet) }
                    oneLiner(sheet: sheet, topicId: topic.id)
                } else {
                    Text("这个主题还没有文献").font(.subheadline).foregroundStyle(V3.label2)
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
                Text("AI").font(.system(size: 11, weight: .bold)).foregroundStyle(V3.aiText)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(V3.tintSoft, in: RoundedRectangle(cornerRadius: 6))
            }
            if store.matrixRun.running.contains(key) || (c == nil && AIService.currentToken != nil && store.matrixRun.failed[key] == nil) {
                Shimmer(lines: 2)
            } else if let c {
                (Text(c.value) + (c.page.map { Text(" p.\($0)").font(.caption).foregroundColor(V3.tint) } ?? Text("")))
                    .font(.subheadline).lineSpacing(3)
            } else if AIService.currentToken == nil {
                AIKeyLine(action: String(localized: "抽取对比维度"))
            } else {
                AIFailLine(action: String(localized: "抽取"), message: store.matrixRun.failed[key]?.localizedDescription ?? "") {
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
                Label("一句话比较", systemImage: "sparkles").font(.footnote.weight(.semibold)).foregroundStyle(V3.tint)
                if let text { Text(text).font(.subheadline) } else { Shimmer(lines: 1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.vertical, 14)
            .background(V3.tintSoft, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.horizontal, 16).padding(.bottom, 10)
        }
    }
}
