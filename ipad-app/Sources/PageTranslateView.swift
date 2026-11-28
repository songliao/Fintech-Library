import SwiftUI

struct PageTranslateTarget: Identifiable, Hashable {
    var id: String { "\(docId)#\(page)" }
    let docId: String
    let page: Int
}

struct PageTranslateView: View {
    @Environment(LibraryStore.self) private var store
    let target: PageTranslateTarget
    var includeOriginal = true

    @State private var phase: Phase = .loading
    @State private var translation: AIService.PageTranslation?
    @State private var errorText: String?
    @State private var task: Task<Void, Never>?
    @State private var showSettings = false
    @State private var confirmRetry = false

    private enum Phase { case loading, working, loaded, failed }

    private var docTitle: String {
        store.data.docs[target.docId]?.title ?? target.docId
    }

    var body: some View {
        ZStack {
            switch phase {
            case .loading, .working:
                loadingState
            case .loaded:
                content
            case .failed:
                failureState
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Ink.bg0)
        .onAppear { start() }
        .onChange(of: target.id) { _, _ in start() }
        .onDisappear { task?.cancel() }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .confirmationDialog("重新翻译本页？", isPresented: $confirmRetry, titleVisibility: .visible) {
            Button("重新翻译（消耗 token）", role: .destructive) { start(force: true) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将使用当前服务商与模型重新生成第 \(target.page) 页译文。")
        }
    }

    private var loadingState: some View {
        VStack(spacing: 15) {
            ProgressView()
                .controlSize(.large)
                .tint(Ink.gold)
            Text(phase == .loading ? "正在读取翻译缓存" : "AI 正在翻译本页")
                .font(.headline)
                .foregroundStyle(Ink.ink)
            Text("第 \(target.page) 页 · \(AIService.provider.displayName) · \(AIService.model)")
                .font(.caption)
                .foregroundStyle(Ink.muted)
                .multilineTextAlignment(.center)
            Text("保留公式、专业术语与原始段落结构")
                .font(.caption)
                .foregroundStyle(Ink.faint)
        }
        .frame(maxWidth: .infinity)
        .padding(32)
    }

    @ViewBuilder
    private var content: some View {
        if let translation {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        Image(systemName: "character.book.closed")
                            .foregroundStyle(Ink.cyan)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("第 \(target.page) 页 · AI 对照")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Ink.ink)
                            Text("\(translation.model) · \(translation.segments.count) 段 · 已缓存")
                                .font(.caption2)
                                .foregroundStyle(Ink.muted)
                        }
                        Spacer()
                        Button { confirmRetry = true } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Ink.inkDim)
                                .frame(width: 32, height: 32)
                                .background(Ink.bg1, in: Circle())
                                .overlay(Circle().strokeBorder(Ink.line, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("重新翻译本页")
                    }
                    ForEach(Array(translation.segments.enumerated()), id: \.offset) { index, segment in
                        segmentCard(index: index + 1, segment: segment)
                    }
                    Text("译文由 AI 生成，重要术语与结论请结合原文核对。")
                        .font(.caption2)
                        .foregroundStyle(Ink.faint)
                        .padding(.top, 4)
                }
                .padding(16)
            }
            .scrollIndicators(.visible)
        }
    }

    private func segmentCard(index: Int, segment: AIService.PageSegment) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(String(format: "%02d", index))
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(Ink.gold)
                Rectangle().fill(Ink.line).frame(height: 1)
            }
            if includeOriginal {
                VStack(alignment: .leading, spacing: 5) {
                    caption("原文", color: Ink.muted)
                    Text(segment.orig)
                        .font(Serif.font(14.5))
                        .foregroundStyle(Ink.inkDim)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                Rectangle().fill(Ink.line).frame(height: 1)
            }
            VStack(alignment: .leading, spacing: 5) {
                caption("译文", color: Ink.cyan)
                Text(segment.trans)
                    .font(.body)
                    .foregroundStyle(Ink.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 16)
                .fill(Ink.cyan.opacity(0.75))
                .frame(width: 3)
        }
    }

    private func caption(_ title: String, color: Color) -> some View {
        Text(title)
            .font(.caption2.weight(.bold).smallCaps())
            .tracking(1.2)
            .foregroundStyle(color)
    }

    private var failureState: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle.weight(.light))
                .foregroundStyle(Ink.amber)
            Text("本页翻译未完成")
                .font(.headline)
                .foregroundStyle(Ink.ink)
            Text(errorText ?? "请稍后重试。")
                .font(.subheadline)
                .foregroundStyle(Ink.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            HStack(spacing: 10) {
                Button("重试") { start(force: true) }
                    .buttonStyle(GoldButtonStyle())
                if AIService.currentToken == nil {
                    Button("配置 API Key") { showSettings = true }
                        .buttonStyle(CyanButtonStyle())
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(32)
    }

    private func start(force: Bool = false) {
        task?.cancel()
        if !force, let cached = AIService.loadPageTranslation(id: target.docId, page: target.page, store: store) {
            translation = cached
            phase = .loaded
            return
        }
        phase = .working
        errorText = nil
        task = Task { @MainActor in
            do {
                let result = try await AIService.translatePage(
                    id: target.docId,
                    page: target.page,
                    store: store,
                    useCache: !force
                )
                translation = result
                phase = .loaded
                store.toast("第 \(target.page) 页对照翻译完成（\(result.segments.count) 段）", kind: .success)
            } catch is CancellationError {
                phase = .loading
            } catch {
                errorText = error.localizedDescription
                phase = .failed
            }
        }
    }
}
