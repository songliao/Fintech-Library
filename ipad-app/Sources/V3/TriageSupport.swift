import SwiftUI

// M2 待整理共用逻辑：AI 建议、接受 / 稍后 / 换主题（§4.2、§4.3、G-08、G-09、G-30）

enum DocAIState {
    case loading
    case error(String)
    case nokey
    case ready
    /// 尚未编目（有 Key 时会自动补跑）
    case none
}

extension LibraryStore {
    func aiState(_ doc: Doc) -> DocAIState {
        if aiAnalyzing.contains(doc.id) { return .loading }
        if let err = aiFailed[doc.id] {
            if case AIError.noToken = err { return .nokey }
            return .error(err.localizedDescription)
        }
        let t = doc.triage
        if t?.suggestedTopicId != nil || t?.suggestedNewTopic != nil { return .ready }
        if AIService.currentToken == nil { return .nokey }
        return .none
    }

    /// 建议卡显示的主题：手动选择优先，其次 AI 建议（已有主题或待新建的主题名）
    func suggestion(for doc: Doc, chosen: String?) -> (name: String, color: Color, manual: Bool)? {
        if let chosen, let t = knowledge.topic(chosen) { return (t.name, t.color, true) }
        if let t = knowledge.topic(doc.triage?.suggestedTopicId) { return (t.name, t.color, false) }
        if let name = doc.triage?.suggestedNewTopic {
            return (name, V3.topicColor(knowledge.topics.count), false)
        }
        return nil
    }

    /// 接受归档。返回归入的主题名；没有可用主题时返回 nil（调用方应打开换主题菜单）
    @discardableResult
    func acceptTriage(_ id: String, chosen: String?) -> String? {
        guard let doc = data.docs[id] else { return nil }
        let topic: Topic?
        if let chosen, let t = knowledge.topic(chosen) {
            topic = t
        } else if let t = knowledge.topic(doc.triage?.suggestedTopicId) {
            topic = t
        } else if let name = doc.triage?.suggestedNewTopic {
            topic = knowledge.createTopic(named: name)
        } else {
            topic = nil
        }
        guard let topic else { return nil }
        fileDoc(id, topicId: topic.id)
        toast(String(localized: "Filed into “\(topic.name)”. Map updated."), kind: .success, icon: "checkmark.circle.fill")
        return topic.name
    }

    /// 「稍后」：移出待整理队列（G-09）
    func deferTriage(_ id: String) {
        setTriage(id, .later)
        toast(String(localized: "Moved to “Later”"), icon: "clock")
    }

    /// 待整理里还没编目过的文献：有 Key 时自动补跑一次 AI 编目
    func analyzeUnsuggestedPending() {
        guard AIService.currentToken != nil else { return }
        let ids = pendingDocs.filter { if case .none = aiState($0) { return true } else { return false } }.map(\.id)
        guard !ids.isEmpty else { return }
        Task { await AIService.analyzeBatch(ids: ids, store: self) }
    }
}

/// 骨架闪烁（G-30）
struct Shimmer: View {
    var lines = 3
    @State private var phase: CGFloat = -1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<lines, id: \.self) { i in
                GeometryReader { geo in
                    RoundedRectangle(cornerRadius: 6)
                        .fill(LinearGradient(colors: [V3.fill3, V3.fill4, V3.fill3],
                                             startPoint: UnitPoint(x: phase, y: 0), endPoint: UnitPoint(x: phase + 1, y: 0)))
                        .frame(width: geo.size.width * [0.92, 0.78, 0.60, 0.85][i % 4])
                }
                .frame(height: 12)
                .padding(.vertical, 3.5)
            }
        }
        .padding(.vertical, 3.5)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) { phase = 1 }
        }
        .accessibilityLabel("Generating")
    }
}

/// 失败行：「{动作}失败：原因」+「重试」
struct AIFailLine: View {
    var action: String
    var message: String
    var retry: () -> Void
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "xmark")
            Text("\(action) failed: \(message)").fixedSize(horizontal: false, vertical: true)
            Button(action: retry) { Text("Retry").v3TapArea(vertical: 14, horizontal: 8) }.fontWeight(.semibold).foregroundStyle(V3.tint).padding(.leading, 6)
        }
        .font(.footnote)
        .foregroundStyle(V3.red)
    }
}

/// 无 Key 行：「需要先设置 API Key 才能{动作}」+「去设置」
struct AIKeyLine: View {
    var action: String
    @Environment(ShellRouter.self) private var router
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "sparkles")
            Text("Set an API key to use this: \(action)").fixedSize(horizontal: false, vertical: true)
            Button { router.showSettings = true } label: { Text("Open Settings").v3TapArea(vertical: 14, horizontal: 8) }.fontWeight(.semibold).foregroundStyle(V3.tint).padding(.leading, 6)
        }
        .font(.footnote)
        .foregroundStyle(V3.label2)
    }
}

/// G-08 换主题菜单（玻璃弹出菜单）
struct TopicPickerContent: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var title: LocalizedStringKey = "File into topic"
    var current: String?
    var allowNew = true
    var onPick: (String) -> Void
    @State private var askingName = false
    @State private var newName = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(V3.label2)
                    .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 4)
                ForEach(store.knowledge.topics) { t in
                    Button {
                        onPick(t.id)
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            TopicDot(color: t.color)
                            Text(t.name).foregroundStyle(V3.label)
                            Spacer()
                            if t.id == current { Image(systemName: "checkmark.circle").foregroundStyle(V3.label2) }
                        }
                        .font(.v3(15))
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if allowNew {
                    Divider().padding(.vertical, 4)
                    Button { askingName = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "plus").font(.v3(18, upTo: .xxLarge)).foregroundStyle(V3.label2)
                            Text("New topic…").foregroundStyle(V3.label)
                            Spacer()
                        }
                        .font(.v3(15))
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 6)
        }
        .frame(width: 300)
        .frame(maxHeight: 420)
        .fixedSize(horizontal: false, vertical: true)
        .presentationCompactAdaptation(.popover)
        .alert("New topic…", isPresented: $askingName) {
            TextField("Name the new topic, then create it", text: $newName)
            Button("Cancel", role: .cancel) { newName = "" }
            Button("Create") {
                let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                newName = ""
                guard !name.isEmpty else { return }
                onPick(store.knowledge.createTopic(named: name).id)
                dismiss()
            }
        }
    }
}
