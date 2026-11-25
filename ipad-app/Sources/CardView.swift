import SwiftUI

struct TypeBadge: View {
    let type: String
    var body: some View {
        Text(DocType(rawValue: type)?.label ?? type)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(Ink.inkDim)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Ink.bg3, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Ink.line, lineWidth: 1))
    }
}

struct Stars: View {
    let rating: Int
    var size: CGFloat = 10
    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...5, id: \.self) { i in
                Image(systemName: i <= rating ? "star.fill" : "star")
                    .font(.system(size: size))
                    .foregroundStyle(i <= rating ? Ink.gold : Ink.faint.opacity(0.55))
            }
        }
    }
}

struct StatusDot: View {
    let status: String
    var body: some View {
        let s = ReadStatus(rawValue: status) ?? .unread
        HStack(spacing: 5) {
            Circle().fill(s.color).frame(width: 6, height: 6)
            Text(s.label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Ink.muted)
        }
    }
}

struct TagChip: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(Ink.muted)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Ink.bg1, in: Capsule())
            .overlay(Capsule().strokeBorder(Ink.line, lineWidth: 1))
            .lineLimit(1)
    }
}

struct SelectionRing: View {
    let selected: Bool
    var body: some View {
        ZStack {
            if selected {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Ink.gold, lineWidth: 1.5)
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(Ink.gold)
                    .background(Circle().fill(Ink.bg0).padding(2))
                    .padding(8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
        }
        .allowsHitTesting(false)
    }
}

struct CardView: View {
    let doc: Doc
    let selecting: Bool
    let selected: Bool
    let cached: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                TypeBadge(type: doc.type)
                if let year = doc.year {
                    Text(String(year))
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(Ink.faint)
                }
                Spacer()
                if cached {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12))
                        .foregroundStyle(Ink.cyan)
                        .accessibilityLabel("已有重排缓存")
                }
                if doc.favorite {
                    Image(systemName: "star.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Ink.gold)
                }
            }
            Text(doc.title)
                .font(Serif.font(16.5, weight: .semibold))
                .foregroundStyle(Ink.ink)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Text(doc.authorLine.isEmpty ? "未知作者" : doc.authorLine)
                .font(.system(size: 12))
                .foregroundStyle(Ink.muted)
                .lineLimit(1)
            if !doc.tags.isEmpty {
                HStack(spacing: 5) {
                    ForEach(doc.tags.prefix(3), id: \.self) { TagChip(text: $0) }
                }
            }
            Spacer(minLength: 2)
            HStack {
                StatusDot(status: doc.status)
                Spacer()
                Stars(rating: doc.rating)
                Text("\(doc.pages)p")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Ink.faint)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 196, alignment: .topLeading)
        .cardSurface()
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: 12, bottomLeadingRadius: 12)
                .fill(doc.topicColor)
                .frame(width: 3)
        }
        .overlay(SelectionRing(selected: selecting && selected))
        .shadow(color: Ink.shadow.opacity(0.4), radius: 12, y: 6)
        .opacity(selecting && !selected ? 0.72 : 1)
    }
}

struct RowView: View {
    let doc: Doc
    let selecting: Bool
    let selected: Bool
    let cached: Bool

    var body: some View {
        HStack(spacing: 12) {
            UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 8)
                .fill(doc.topicColor)
                .frame(width: 3, height: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text(doc.title)
                    .font(Serif.font(15, weight: .semibold))
                    .foregroundStyle(Ink.ink)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    Text(doc.authorLine.isEmpty ? "未知作者" : doc.authorLine)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Ink.muted)
                        .lineLimit(1)
                    if let year = doc.year {
                        Text(String(year))
                            .font(.system(size: 11.5).monospacedDigit())
                            .foregroundStyle(Ink.faint)
                    }
                }
            }
            Spacer()
            if cached {
                Image(systemName: "sparkles")
                    .font(.system(size: 12))
                    .foregroundStyle(Ink.cyan)
            }
            if doc.favorite {
                Image(systemName: "star.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(Ink.gold)
            }
            Stars(rating: doc.rating)
            StatusDot(status: doc.status)
            Text("\(doc.pages)p")
                .font(.system(size: 11.5).monospacedDigit())
                .foregroundStyle(Ink.faint)
                .frame(width: 42, alignment: .trailing)
            if selecting {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18))
                    .foregroundStyle(selected ? Ink.gold : Ink.faint)
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(Ink.bg2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(selecting && selected ? Ink.gold : Ink.line, lineWidth: selecting && selected ? 1.5 : 1)
        )
    }
}