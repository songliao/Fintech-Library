import SwiftUI
import UIKit

/// 从微信公众号文章 / 普通网页链接导入正文，保存为一篇离线文献
struct AddLinkView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var onSaved: ((String) -> Void)? = nil

    @State private var urlText = ""
    @State private var article: WebArticle?
    @State private var busy = false
    @State private var saving = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("粘贴公众号文章或网页链接", text: $urlText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .textContentType(.URL)
                    Button {
                        if let s = UIPasteboard.general.string, !s.isEmpty {
                            urlText = s
                            article = nil
                            errorText = nil
                        }
                    } label: {
                        Label("从剪贴板粘贴", systemImage: "doc.on.clipboard")
                    }
                    Button {
                        Task { await fetch() }
                    } label: {
                        HStack {
                            Label("抓取内容", systemImage: "arrow.down.circle")
                            Spacer()
                            if busy { ProgressView() }
                        }
                    }
                    .disabled(busy || saving || urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } header: {
                    Text("链接")
                } footer: {
                    Text("支持微信公众号文章与普通网页。正文、图片与文字版 PDF 会离线存入书库，之后可搜索、编目、逐段翻译。")
                }

                if let errorText {
                    Section {
                        Text(errorText)
                            .font(.footnote)
                            .foregroundStyle(Ink.red)
                    }
                }

                if let a = article {
                    Section("内容预览") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(a.title)
                                .font(.headline)
                            Text([a.site, a.author, a.publishedDate].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(Ink.muted)
                            Text("正文约 \(a.plainText.count) 字 · \(WebImporter.imageURLs(in: a.bodyHTML).count) 张图片")
                                .font(.caption)
                                .foregroundStyle(Ink.faint)
                        }
                        .padding(.vertical, 4)
                    }
                    Section {
                        Button {
                            save()
                        } label: {
                            HStack {
                                Spacer()
                                if saving { ProgressView().padding(.trailing, 6) }
                                Text("保存到书库")
                                Spacer()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Ink.gold)
                        .disabled(saving)
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    }
                }
            }
            .navigationTitle("从链接导入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .task {
            #if DEBUG
            // UI 测试钩子：用本地 HTML 文件模拟一次公众号文章抓取
            if let path = ProcessInfo.processInfo.environment["FLIB_WEB_IMPORT_FIXTURE"], !path.isEmpty {
                urlText = "https://mp.weixin.qq.com/s/fixture-article"
                await fetch()
            }
            #endif
        }
    }

    private func fetch() async {
        guard !busy else { return }
        errorText = nil
        article = nil
        busy = true
        defer { busy = false }
        do {
            article = try await WebImporter.fetch(urlText)
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func save() {
        guard let a = article, !saving else { return }
        saving = true
        store.importWebArticle(a) { id in
            saving = false
            if let id { onSaved?(id) }
        }
    }
}
