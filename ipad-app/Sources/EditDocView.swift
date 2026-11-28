import SwiftUI

struct EditDocView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSize
    let id: String

    @State private var title = ""
    @State private var authors = ""
    @State private var year = ""
    @State private var type = "paper"
    @State private var venue = ""
    @State private var topics = Set<String>()
    @State private var newTopic = ""
    @State private var abstract = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("标题", text: $title, axis: .vertical)
                        .lineLimit(2...4)
                    TextField("作者（逗号分隔）", text: $authors)
                    TextField("年份", text: $year)
                        .keyboardType(.numberPad)
                    Picker("体裁", selection: $type) {
                        ForEach(DocType.allCases) { t in Text(t.label).tag(t.rawValue) }
                    }
                    TextField("来源 / 会议 / 期刊", text: $venue)
                }
                Section {
                    ForEach(Array(topics).sorted(), id: \.self) { t in
                        HStack(spacing: 8) {
                            Circle().fill(TopicMeta.color(t)).frame(width: 8, height: 8)
                            Text(t)
                                .font(.system(size: 14))
                            Spacer()
                            Button {
                                topics.remove(t)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 15))
                                    .foregroundStyle(Ink.faint)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("移除主题 \(t)")
                        }
                    }
                    HStack {
                        TextField("添加研究主题", text: $newTopic)
                            .onSubmit(addTopic)
                        Button("添加", action: addTopic)
                            .disabled(newTopic.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: {
                    Text("研究主题")
                } footer: {
                    Text("AI 编目会自动生成主题；也可手动添加或移除。")
                }
                Section("摘要") {
                    TextEditor(text: $abstract)
                        .frame(minHeight: 120)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Ink.bg0)
            .frame(maxWidth: hSize == .regular ? 820 : .infinity)
            .navigationTitle("编辑文献")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        store.update(id) { doc in
                            doc.title = title.trimmingCharacters(in: .whitespaces).isEmpty ? doc.title : title.trimmingCharacters(in: .whitespaces)
                            doc.authors = authors.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                            doc.year = Int(year.trimmingCharacters(in: .whitespaces))
                            doc.type = type
                            doc.venue = venue
                            doc.topics = Array(topics)
                            doc.abstract = abstract
                        }
                        store.toast("已保存修改", kind: .success)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                guard let doc = store.data.docs[id] else { return }
                title = doc.title
                authors = doc.authors.joined(separator: ", ")
                year = doc.year.map(String.init) ?? ""
                type = doc.type
                venue = doc.venue
                topics = Set(doc.topics)
                abstract = doc.abstract
            }
        }
        .presentationDetents([.large])
    }

    private func addTopic() {
        let t = newTopic.trimmingCharacters(in: .whitespaces)
        if !t.isEmpty && !topics.contains(t) {
            topics.insert(t)
        }
        newTopic = ""
    }
}