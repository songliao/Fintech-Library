import SwiftUI

struct TypeBadge: View {
    let type: String
    var body: some View {
        Text(DocType(rawValue: type)?.label ?? type)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(Ink.gold)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Ink.goldSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

struct Stars: View {
    let rating: Int
    var size: CGFloat = 11
    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...5, id: \.self) { i in
                Image(systemName: i <= rating ? "star.fill" : "star")
                    .font(.system(size: size))
                    .foregroundStyle(i <= rating ? Ink.gold : Ink.faint.opacity(0.55))
            }
        }
        .accessibilityLabel("评分 \(rating) 星")
    }
}

struct StatusDot: View {
    let status: String
    var body: some View {
        let s = ReadStatus(rawValue: status) ?? .unread
        HStack(spacing: 5) {
            Circle().fill(s.color).frame(width: 6, height: 6)
            Text(s.label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(Ink.muted)
        }
    }
}

struct TagChip: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(Ink.muted)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Ink.bg2, in: Capsule())
            .overlay(Capsule().strokeBorder(Ink.line, lineWidth: 1))
            .lineLimit(1)
    }
}

struct SelectionRing: View {
    let selected: Bool
    var body: some View {
        ZStack {
            if selected {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Ink.gold, lineWidth: 2)
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Ink.gold)
                    .background(Circle().fill(Ink.bg1).padding(2))
                    .padding(10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
        }
        .allowsHitTesting(false)
    }
}

struct PaperCover: View {
    let doc: Doc
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(doc.topicColor.opacity(0.12))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(doc.topicColor.opacity(0.28), lineWidth: 1))
            VStack(alignment: .leading, spacing: 5) {
                Image(systemName: DocType(rawValue: doc.type)?.icon ?? "doc.text")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(doc.topicColor)
                RoundedRectangle(cornerRadius: 1)
                    .fill(doc.topicColor.opacity(0.35))
                    .frame(width: 21, height: 2)
                RoundedRectangle(cornerRadius: 1)
                    .fill(doc.topicColor.opacity(0.2))
                    .frame(width: 15, height: 2)
            }
            .padding(8)
        }
        .frame(width: 44, height: 58)
    }
}

struct CardView: View {
    let doc: Doc
    let selecting: Bool
    let selected: Bool
    let cached: Bool
    @Environment(\.horizontalSizeClass) private var hSize

    private var compact: Bool { hSize == .compact }
    private var excerpt: String { doc.abstractZh ?? doc.abstract }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TypeBadge(type: doc.type)
                if let year = doc.year {
                    Text(String(year))
                        .font(.caption.weight(.medium).monospacedDigit())
                        .foregroundStyle(Ink.faint)
                }
                Spacer(minLength: 4)
                if cached {
                    Image(systemName: "sparkles")
                        .font(.caption)
                        .foregroundStyle(Ink.cyan)
                        .accessibilityLabel("已有重排缓存")
                }
                if doc.favorite {
                    Image(systemName: "star.fill")
                        .font(.caption)
                        .foregroundStyle(Ink.gold)
                        .accessibilityLabel("已收藏")
                }
            }
            HStack(alignment: .top, spacing: 11) {
                PaperCover(doc: doc)
                Text(doc.title)
                    .font(Serif.font(compact ? 17 : 18, weight: .semibold))
                    .foregroundStyle(Ink.ink)
                    .lineLimit(compact ? 4 : 3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(doc.authorLine.isEmpty ? "未知作者" : doc.authorLine)
                .font(.subheadline)
                .foregroundStyle(Ink.muted)
                .lineLimit(1)
            if !compact && !excerpt.isEmpty {
                Text(excerpt)
                    .font(.caption)
                    .foregroundStyle(Ink.inkDim)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !doc.tags.isEmpty {
                HStack(spacing: 5) {
                    ForEach(doc.tags.prefix(compact ? 2 : 3), id: \.self) { TagChip(text: $0) }
                }
            }
            Spacer(minLength: 4)
            HStack(spacing: 8) {
                StatusDot(status: doc.status)
                Spacer()
                if doc.rating > 0 { Stars(rating: doc.rating) }
                Text("\(doc.pages) 页")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Ink.faint)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: compact ? 218 : 252, alignment: .topLeading)
        .cardSurface()
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 16)
                .fill(doc.topicColor)
                .frame(width: 3)
        }
        .overlay(SelectionRing(selected: selecting && selected))
        .shadow(color: Ink.shadow.opacity(0.45), radius: 12, y: 5)
        .opacity(selecting && !selected ? 0.72 : 1)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct RowView: View {
    let doc: Doc
    let selecting: Bool
    let selected: Bool
    let cached: Bool
    @Environment(\.horizontalSizeClass) private var hSize

    private var compact: Bool { hSize == .compact }

    var body: some View {
        HStack(spacing: 12) {
            PaperCover(doc: doc)
                .frame(width: 34, height: 46)
            VStack(alignment: .leading, spacing: 5) {
                Text(doc.title)
                    .font(Serif.font(15, weight: .semibold))
                    .foregroundStyle(Ink.ink)
                    .lineLimit(compact ? 2 : 1)
                HStack(spacing: 8) {
                    Text(doc.authorLine.isEmpty ? "未知作者" : doc.authorLine)
                        .font(.caption)
                        .foregroundStyle(Ink.muted)
                        .lineLimit(1)
                    if let year = doc.year {
                        Text(String(year))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Ink.faint)
                    }
                }
            }
            Spacer(minLength: 8)
            if !compact {
                if cached {
                    Image(systemName: "sparkles")
                        .font(.caption)
                        .foregroundStyle(Ink.cyan)
                }
                if doc.favorite {
                    Image(systemName: "star.fill")
                        .font(.caption)
                        .foregroundStyle(Ink.gold)
                }
                if doc.rating > 0 { Stars(rating: doc.rating) }
            }
            StatusDot(status: doc.status)
            if selecting {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Ink.gold : Ink.faint)
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .background(Ink.bg1, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(selecting && selected ? Ink.gold : Ink.line, lineWidth: selecting && selected ? 2 : 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
