import SwiftUI

struct SearchResultsView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.horizontalSizeClass) private var hSize
    var onOpenDetail: (String) -> Void
    var onOpenPDF: (String, Int) -> Void
    var onOpenAI: (String) -> Void

    private var compact: Bool { hSize == .compact }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                if !store.hasSearchFilter {
                    searchPrompt
                } else {
                    HStack {
                        Text("搜索结果")
                            .font(.title3.weight(.semibold))
                            .fontDesign(.serif)
                            .foregroundStyle(Ink.ink)
                        Text("\(store.filtered.count) 篇文献")
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(Ink.gold)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Ink.goldSoft, in: Capsule())
                        Spacer()
                        Button("清除") { store.clearSearch() }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Ink.cyan)
                            .frame(minHeight: Design.minTap)
                    }
                    if store.filtered.isEmpty {
                        emptyResults
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: compact ? 270 : 292), spacing: 16)], spacing: 16) {
                            ForEach(store.filtered) { doc in
                                Button { onOpenDetail(doc.id) } label: {
                                    CardView(doc: doc, selecting: false, selected: false, cached: store.aiMeta[doc.id] != nil)
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button { onOpenPDF(doc.id, 1) } label: { Label("阅读 PDF", systemImage: "doc.richtext") }
                                    Button { onOpenAI(doc.id) } label: { Label("AI 阅读", systemImage: "sparkles") }
                                }
                                .accessibilityLabel("\(doc.title)，\(DocType(rawValue: doc.type)?.label ?? "文献")")
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: Design.contentWidth, alignment: .leading)
            .padding(.horizontal, compact ? 16 : 28)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .background(Ink.bg0)
        .scrollIndicators(.automatic)
    }

    private var searchPrompt: some View {
        VStack(spacing: 14) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(Ink.gold)
            Text("搜索你的研究库")
                .font(.title3.weight(.semibold))
                .fontDesign(.serif)
                .foregroundStyle(Ink.ink)
            Text("支持标题、作者、来源、摘要、研究主题与标签。")
                .font(.subheadline)
                .foregroundStyle(Ink.muted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 72)
    }

    private var emptyResults: some View {
        VStack(spacing: 12) {
            Image(systemName: "text.magnifyingglass")
                .font(.largeTitle.weight(.light))
                .foregroundStyle(Ink.faint)
            Text("没有找到匹配的文献")
                .font(.headline)
                .foregroundStyle(Ink.inkDim)
            Text("试试更短的关键词，或搜索作者与研究主题。")
                .font(.subheadline)
                .foregroundStyle(Ink.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .cardSurface()
    }
}
