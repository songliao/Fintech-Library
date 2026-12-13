import SwiftUI

struct PageTranslateTarget: Identifiable, Hashable {
    var id: String { "\(docId)#\(page)" }
    let docId: String
    let page: Int
}

struct PageTranslateView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    let target: PageTranslateTarget
    var includeOriginal = true
    var paper: ReaderPaper = .warm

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
        .background(paper.color(colorScheme))
        .onAppear { start() }
        .onChange(of: target.id) { _, _ in start() }
        .onDisappear { task?.cancel() }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .confirmationDialog("Translate this page again?", isPresented: $confirmRetry, titleVisibility: .visible) {
            Button("Translate again (uses tokens)", role: .destructive) { start(force: true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The current provider and model will translate page \(target.page) again.")
        }
    }

    private var loadingState: some View {
        VStack(spacing: 15) {
            ProgressView()
                .controlSize(.large)
                .tint(Ink.gold)
            Text(phase == .loading ? "Reading the translation cache" : "AI is translating this page")
                .font(.headline)
                .foregroundStyle(Ink.ink)
            Text("Page \(target.page) · \(AIService.provider.displayName) · \(AIService.model)")
                .font(.caption)
                .foregroundStyle(Ink.muted)
                .multilineTextAlignment(.center)
            Text("Keeps formulas, technical terms and the original paragraph structure")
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
                            Text("Page \(target.page) · AI side by side")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Ink.ink)
                            Text("\(translation.model) · \(translation.segments.count) segments · Cached")
                                .font(.caption)
                                .foregroundStyle(Ink.muted)
                        }
                        Spacer()
                        Button { confirmRetry = true } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Ink.inkDim)
                                .frame(width: Design.minTap, height: Design.minTap)
                                .glassSurface(in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Translate this page again")
                    }
                    ForEach(Array(translation.segments.enumerated()), id: \.offset) { index, segment in
                        segmentCard(index: index + 1, segment: segment)
                    }
                    Text("Translated by AI. Check key terms and findings against the original.")
                        .font(.caption)
                        .foregroundStyle(Ink.faint)
                        .padding(.top, 4)
                }
                .padding(16)
            }
            .scrollIndicators(.automatic)
        }
    }

    private func segmentCard(index: Int, segment: AIService.PageSegment) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(String(format: "%02d", index))
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(Ink.gold)
                Divider()
            }
            if includeOriginal {
                VStack(alignment: .leading, spacing: 5) {
                    caption(String(localized: "Original"), color: Ink.muted)
                    Text(segment.orig)
                        .font(Serif.font(14.5))
                        .foregroundStyle(Ink.inkDim)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                Divider()
            }
            VStack(alignment: .leading, spacing: 5) {
                caption(String(localized: "Translated text"), color: Ink.cyan)
                Text(segment.trans)
                    .font(.body)
                    .foregroundStyle(Ink.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 16)
    }

    private func caption(_ title: String, color: Color) -> some View {
        Text(title)
            .font(.caption.weight(.bold).smallCaps())
            .tracking(1.2)
            .foregroundStyle(color)
    }

    private var failureState: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle.weight(.light))
                .foregroundStyle(Ink.amber)
            Text("This page wasn't translated")
                .font(.headline)
                .foregroundStyle(Ink.ink)
            Text(errorText ?? String(localized: "Please try again later."))
                .font(.subheadline)
                .foregroundStyle(Ink.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            HStack(spacing: 10) {
                Button("Retry") { start(force: true) }
                    .appProminentAction()
                if AIService.currentToken == nil {
                    Button("Set API key") { showSettings = true }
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
                store.toast(String(localized: "Page \(target.page) translated (\(result.segments.count) segments)"), kind: .success)
            } catch is CancellationError {
                phase = .loading
            } catch {
                errorText = error.localizedDescription
                phase = .failed
            }
        }
    }
}
