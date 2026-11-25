import SwiftUI

struct EditDocView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let id: String

    @State private var title = ""
    @State private var authors = ""
    @State private var year = ""
    @State private var type = "paper"
    @State private var venue = ""
    @State private var topics = Set<String>()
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
                    Picker("类型", selection: $type) {
                        ForEach(DocType.allCases) { t in Text(t.label).tag(t.rawValue) }
                    }
                    TextField("来源 / 会议 / 期刊", text: $venue)
                }
                Section("研究主题") {
                    ForEach(TopicMeta.all, id: \.key) { t in
                        Toggle(isOn: Binding(
                            get: { topics.contains(t.key) },
                            set: { on in
                                if on { topics.insert(t.key) } else { topics.remove(t.key) }
                            }
                        )) {
                            HStack(spacing: 8) {
                                Circle().fill(t.color).frame(width: 8, height: 8)
                                Text(t.name)
                            }
                        }
                    }
                }
                Section("摘要") {
                    TextEditor(text: $abstract)
                        .frame(minHeight: 120)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Ink.bg1)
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
                            doc.topics = TopicMeta.all.map(\.key).filter { topics.contains($0) }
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
}