import SwiftUI

/// 正文内嵌的引用 chip（原型 .cite：高 20、圆角 6、tint-soft 底；选中为 tint 实底白字）。
/// iOS 18 起用 TextRenderer 画圆角底；iOS 17 退回为文字背景色。
enum CiteText {
    /// 行内 AI 徽标（iPhone 地图表单「一句话」与正文同段）
    @MainActor
    static func badge(_ label: String) -> Text {
        let t = Text(verbatim: "\u{00A0}") + Text(Image(systemName: "sparkles")) + Text(verbatim: "\u{00A0}\(label)\u{00A0}")
        let styled = t.font(.v3(11, weight: .bold)).foregroundColor(V3.aiText)
        if #available(iOS 18, *) {
            return styled.customAttribute(CiteChipAttribute(on: false)) + Text(verbatim: "  ")
        }
        return styled + Text(verbatim: "  ")
    }

    /// 左右各留出 5pt 内边距（不换行空格），外侧再加 2pt 间隔
    @MainActor
    static func chip(_ label: String, on: Bool, link: URL?) -> Text {
        var s = AttributedString("\u{00A0}" + label + "\u{00A0}")
        s.font = .v3(12, weight: .bold).monospacedDigit()
        s.foregroundColor = on ? .white : V3.tint
        s.link = link
        if #available(iOS 18, *) {
            return Text(verbatim: "\u{2009}") + Text(s).customAttribute(CiteChipAttribute(on: on)) + Text(verbatim: "\u{2009}")
        }
        s.backgroundColor = on ? V3.tint : V3.tintSoft
        return Text(verbatim: "\u{2009}") + Text(s) + Text(verbatim: "\u{2009}")
    }
}

@available(iOS 18, *)
struct CiteChipAttribute: TextAttribute {
    var on: Bool
}

@available(iOS 18, *)
struct CiteChipRenderer: TextRenderer {
    var tint: Color
    var soft: Color

    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        for line in layout {
            for run in line {
                if let chip = run[CiteChipAttribute.self] {
                    let b = run.typographicBounds.rect
                    let rect = CGRect(x: b.minX - 1, y: b.midY - 10, width: b.width + 2, height: 20)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 6, style: .continuous), with: .color(chip.on ? tint : soft))
                }
                ctx.draw(run)
            }
        }
    }
}

extension View {
    @ViewBuilder
    func v3CiteChips() -> some View {
        if #available(iOS 18, *) {
            textRenderer(CiteChipRenderer(tint: V3.tint, soft: V3.tintSoft))
        } else {
            self
        }
    }
}

/// 「AI」小徽标（矩阵表头、iPhone 比较卡）
struct AITag: View {
    var body: some View {
        Text(verbatim: "AI").font(.v3(11, weight: .bold)).foregroundStyle(V3.aiText).fixedSize()
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(LinearGradient(colors: [Color(hex: 0x5856D6).opacity(0.16), Color(hex: 0x0A84FF).opacity(0.16)],
                                       startPoint: .leading, endPoint: .trailing),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}
