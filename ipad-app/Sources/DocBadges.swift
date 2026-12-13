import SwiftUI

struct TypeBadge: View {
    let type: String
    var body: some View {
        Text(DocType(rawValue: type)?.label ?? type)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Ink.gold)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Ink.goldSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

struct StatusDot: View {
    let status: String
    var body: some View {
        let s = ReadStatus(rawValue: status) ?? .unread
        HStack(spacing: 5) {
            Circle().fill(s.color).frame(width: 6, height: 6)
            Text(s.label)
                .font(.caption.weight(.medium))
                .foregroundStyle(Ink.muted)
        }
    }
}

/// 卡片底部的阅读进度：细进度条 + 百分比，不引入额外装饰色块
struct ReadingProgress: View {
    let doc: Doc
    private var fraction: Double { doc.progressFraction }
    private var percent: Int { Int((fraction * 100).rounded()) }

    var body: some View {
        HStack(spacing: 8) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Ink.bg3)
                    Capsule().fill(Ink.gold.opacity(0.9))
                        .frame(width: max(0, geo.size.width * fraction))
                }
            }
            .frame(height: 4)
            Text("\(percent)%")
                .font(.caption2.weight(.medium).monospacedDigit())
                .foregroundStyle(Ink.faint)
                .frame(width: 34, alignment: .trailing)
        }
        .accessibilityLabel("Reading progress \(percent)%")
    }
}
