import PDFKit
import SwiftUI

struct PageTranslateTarget: Identifiable, Hashable {
    var id: String { "\(docId)#\(page)" }
    let docId: String
    let page: Int
}

/// 单页左右对照翻译（原文 | 中文；公式与术语保留）
struct PageTranslateView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSize
    let target: PageTranslateTarget

    @State private var phase: Phase = .loading
    @State private var translation: AIService.PageTranslation?
    @State private var errorText: String?
    @State private var started = false

    enum Phase { case loading, working, loaded, failed }

    private var docTitle: String {
        store.data.docs[target.docId]?.title ?? target.docId
    }

    var body: some View {
        Group {
            switch phase {
            case .loading, .working:
                VStack(spacing: 16) {
                    ProgressView().controlSize(.large).tint(Ink.gold)
                    Text(phase == .loading ? "载入缓存…" : "翻译中…")
                        .font(Serif.font(16, weight: .semibold))
                        .foregroundStyle(Ink.ink)
                    Text("第 \(target.page) 页 · 逐段对照 · 公式与术语保留")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Ink.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loaded:
                comparePage
            case .failed:
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(Ink.amber)
                    Text(errorText ?? "翻译失败")
                        .font(.system(size: 13))
                        .foregroundStyle(Ink.muted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 340)
                    Button("重试") { start(force: true) }
                        .buttonStyle(GoldButtonStyle())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Ink.bg0)
        .navigationTitle("第 \(target.page) 页对照")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("完成") { dismiss() }
            }
            if phase == .loaded {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        start(force: true)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("重新翻译本页")
                }
            }
        }
        .onAppear { start() }
    }

    @ViewBuilder
    private var comparePage: some View {
        if let t = translation {
            let bodyHTML = AIService.pageCompareHTML(t, docTitle: docTitle, page: target.page)
            ReaderWebView(
                html: ReaderShellBridge.shell(doc: store.data.docs[target.docId], body: bodyHTML),
                prefs: ReaderPrefs(),
                figsRoot: store.figsDir,
                onOpenPDF: { _, _ in },
                onProgress: { _ in }
            )
            .ignoresSafeArea(edges: .bottom)
        }
    }

    private func start(force: Bool = false) {
        guard !started || force else { return }
        started = true
        if !force, let t = AIService.loadPageTranslation(id: target.docId, page: target.page, store: store) {
            translation = t
            phase = .loaded
            return
        }
        phase = .working
        Task { @MainActor in
            do {
                let t = try await AIService.translatePage(
                    id: target.docId, page: target.page, store: store
                )
                translation = t
                phase = .loaded
                store.toast("第 \(target.page) 页对照翻译完成（\(t.segments.count) 段）", kind: .success)
            } catch is CancellationError {
                // 用户关闭
            } catch {
                errorText = error.localizedDescription
                phase = .failed
            }
        }
    }
}
