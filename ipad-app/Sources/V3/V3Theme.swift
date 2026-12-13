import SwiftUI
import UIKit

// T-U0：V3 设计系统。数值全部来自 TODO-V3 §3（原型 v3-atlas.html / shared.css）。

enum V3 {
    static func dynamic(light: (UInt32, CGFloat), dark: (UInt32, CGFloat)) -> Color {
        Color(UIColor { trait in
            let (hex, a) = trait.userInterfaceStyle == .dark ? dark : light
            return UIColor(hex: hex).withAlphaComponent(a)
        })
    }

    // §3.2 颜色
    static let tint = dynamic(light: (0x5E5CE6, 1), dark: (0x7D7AFF, 1))
    static let tintSoft = dynamic(light: (0x5E5CE6, 0.13), dark: (0x7D7AFF, 0.20))
    static let canvas = dynamic(light: (0xF4F5FA, 1), dark: (0x0D0D12, 1))
    static let dot = dynamic(light: (0x3C3C5A, 0.13), dark: (0xC8C8FF, 0.09))
    static let highlight = dynamic(light: (0xFFD60A, 0.45), dark: (0xFFD60A, 0.32))
    static let topicPalette: [Color] = [0x5856D6, 0xFF9500, 0x30B0C7, 0xFF2D55, 0x34C759].map { Color(hex: $0) }
    static let aiText = dynamic(light: (0x5856D6, 1), dark: (0xA5A3FF, 1))
    static let brandGradient = LinearGradient(colors: [Color(hex: 0x5E5CE6), Color(hex: 0x30B0C7)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing)

    // 系统语义色
    /// 分段控件选中块（原型 .seg .on：浅色白、深色 #636366）
    static let segmentOn = dynamic(light: (0xFFFFFF, 1), dark: (0x636366, 1))
    static let label = Color(uiColor: .label)
    static let label2 = Color(uiColor: .secondaryLabel)
    static let label3 = Color(uiColor: .tertiaryLabel)
    static let separator = Color(uiColor: .separator)
    static let bg = Color(uiColor: .systemBackground)
    static let bg2 = Color(uiColor: .secondarySystemBackground)
    static let grouped = Color(uiColor: .systemGroupedBackground)
    static let cell = Color(uiColor: .secondarySystemGroupedBackground)
    static let fill3 = Color(uiColor: .tertiarySystemFill)
    static let fill4 = Color(uiColor: .quaternarySystemFill)
    static let red = Color(uiColor: .systemRed)
    static let green = Color(uiColor: .systemGreen)
    static let orange = Color(uiColor: .systemOrange)

    static func topicColor(_ index: Int) -> Color {
        topicPalette[((index % topicPalette.count) + topicPalette.count) % topicPalette.count]
    }

    // §3.4 尺寸
    enum Pad {
        static let sideLeft: CGFloat = 14, sideTop: CGFloat = 46, sideBottom: CGFloat = 96, sideWidth: CGFloat = 280
        static let inspectorWidth: CGFloat = 360
        static let panelRadius: CGFloat = 26
        static let contentLeading: CGFloat = 308
        /// G-01 竖屏时侧栏收起，内容让出 74pt
        static let portraitLeading: CGFloat = 74
        static let dockHeight: CGFloat = 56, dockBottom: CGFloat = 24
    }

    enum Phone {
        static let tabHeight: CGFloat = 62, tabSide: CGFloat = 16, tabBottom: CGFloat = 26
    }
}

extension Topic {
    var color: Color { V3.topicColor(colorIndex) }
}

// MARK: - §3.3 Liquid Glass

/// V3 玻璃：iOS 26 原生 Liquid Glass；iOS 17–25 用 ultraThinMaterial + 0.5pt 白描边 + 阴影；
/// 「降低透明度」时退化为 secondarySystemBackground 实色。
struct V3Glass<S: Shape>: ViewModifier {
    var shape: S
    var tint: Color?
    var interactive = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(tint ?? V3.bg2, in: shape)
                .overlay(shape.stroke(V3.separator.opacity(0.6), lineWidth: 0.5))
        } else if #available(iOS 26, *) {
            content.glassEffect(glass, in: shape)
        } else {
            content
                .background(tint.map { AnyShapeStyle($0.opacity(0.78)) } ?? AnyShapeStyle(.ultraThinMaterial), in: shape)
                .overlay(shape.stroke(Color.white.opacity(scheme == .dark ? 0.14 : 0.55), lineWidth: 0.5))
                .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.12), radius: 15, y: 10)
        }
    }

    @available(iOS 26, *)
    private var glass: Glass {
        var g = Glass.regular
        if let tint { g = g.tint(tint) }
        if interactive { g = g.interactive() }
        return g
    }
}

extension View {
    func v3Glass<S: Shape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(V3Glass(shape: shape, tint: tint, interactive: interactive))
    }

    /// iPad 侧栏 / 检查器面板
    func v3Panel() -> some View {
        v3Glass(in: RoundedRectangle(cornerRadius: V3.Pad.panelRadius, style: .continuous))
    }
}

// MARK: - T-X5 / T-X6 辅助

extension View {
    /// 原型 .pop：弹出菜单。背景用材质保证压在内容上时文字可读；默认出现在按钮下方
    func v3Popover<C: View>(isPresented: Binding<Bool>, edge: Edge = .top, @ViewBuilder content: @escaping () -> C) -> some View {
        popover(isPresented: isPresented, arrowEdge: edge) {
            content()
                .imageScale(.small)
                .presentationBackground(.regularMaterial)
                .presentationCompactAdaptation(.popover)
        }
    }

    /// 视觉尺寸按原型不变，只把可点范围向外扩到约 44pt（T-X6）
    func v3TapArea(vertical dy: CGFloat, horizontal dx: CGFloat = 0) -> some View {
        contentShape(.interaction, TapRect(dx: dx, dy: dy))
    }

    /// 空间固定的控件（标签栏、Dock）：字号不随动态字体放大，长按显示系统「大内容查看器」
    func v3LargeContent(_ title: LocalizedStringKey, icon: String) -> some View {
        accessibilityShowsLargeContentViewer { Label(title, systemImage: icon) }
    }

    /// 「减少动态效果」时关闭本层所有动画，状态直接切换
    func v3Motion() -> some View { modifier(MotionGate()) }
}

struct TapRect: Shape {
    var dx: CGFloat
    var dy: CGFloat
    func path(in rect: CGRect) -> Path { Path(rect.insetBy(dx: -dx, dy: -dy)) }
}

private struct MotionGate: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.transaction { t in if reduceMotion { t.animation = nil; t.disablesAnimations = true } }
    }
}

// MARK: - 画布点阵

struct DotCanvas: View {
    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 22, r: CGFloat = 1.2
            var path = Path()
            var y: CGFloat = step / 2
            while y < size.height {
                var x: CGFloat = step / 2
                while x < size.width {
                    path.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                    x += step
                }
                y += step
            }
            ctx.fill(path, with: .color(V3.dot))
        }
        .background(V3.canvas)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

// MARK: - 小组件

/// AI 徽标（「一句话」「AI 速览」等）
struct AIBadge: View {
    var text: LocalizedStringKey
    var body: some View {
        Label(text, systemImage: "sparkles")
            .labelStyle(TightLabelStyle(spacing: 4))
            .font(.v3(11, weight: .bold))
            .tracking(0.2)
            .foregroundStyle(V3.aiText)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(
                LinearGradient(colors: [Color(hex: 0x5856D6).opacity(0.16), Color(hex: 0x0A84FF).opacity(0.16)],
                               startPoint: .leading, endPoint: .trailing),
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
    }
}

struct TightLabelStyle: LabelStyle {
    var spacing: CGFloat = 4
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: spacing) { configuration.icon; configuration.title }
    }
}

/// 引用编号 chip（问书库）
struct CiteChip: View {
    var index: Int
    var on = false
    var body: some View {
        Text("\(index)")
            .font(.v3(12, weight: .bold).monospacedDigit())
            .foregroundStyle(on ? Color.white : V3.tint)
            .padding(.horizontal, 5)
            .frame(minWidth: 20, minHeight: 20)
            .background(on ? V3.tint : V3.tintSoft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

struct TopicDot: View {
    var color: Color
    var size: CGFloat = 10
    var body: some View {
        Circle().fill(color).frame(width: size, height: size)
    }
}

/// 原型 .btn：普通高 36、圆角 18、15 semibold；small 为卡内小按钮（高 32、14 号）
struct V3ButtonStyle: ButtonStyle {
    var filled = false
    var small = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(TightLabelStyle(spacing: 6))
            .font(.v3(small ? 14 : 15, weight: .semibold))
            .foregroundStyle(filled ? Color.white : V3.tint)
            .padding(.horizontal, 16).padding(.vertical, 4)
            .frame(minHeight: small ? 32 : 36)
            .background(filled ? V3.tint : V3.fill3, in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
            .v3TapArea(vertical: small ? 6 : 4)
    }
}

/// 原型 .ibtn：圆形图标按钮，44（sm 36）
struct V3IconButtonStyle: ButtonStyle {
    var size: CGFloat = 44
    var glass = false
    var background: Color? = nil
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: size >= 44 ? 20 : 17))
            .foregroundStyle(V3.label)
            .frame(width: size, height: size)
            .background { if let background { Circle().fill(background) } }
            .modifier(OptionalGlass(on: glass, shape: Circle()))
            .opacity(configuration.isPressed ? 0.7 : 1)
            // 布局占位按原型尺寸，点击区另外扩到 44
            .v3TapArea(vertical: max(0, (44 - size) / 2), horizontal: max(0, (44 - size) / 2))
    }
}

struct OptionalGlass<S: Shape>: ViewModifier {
    var on: Bool
    var shape: S
    @ViewBuilder
    func body(content: Content) -> some View {
        if on { content.v3Glass(in: shape, interactive: true) } else { content }
    }
}

/// 原型 .search 外观（高 36、圆角 10、fill3）
struct V3SearchFieldStyle: ViewModifier {
    func body(content: Content) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(V3.label2)
            content
        }
        .font(.v3(17))
        .padding(.horizontal, 10).padding(.vertical, 4)
        .frame(minHeight: 36)
        .background(V3.fill3, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .v3TapArea(vertical: 4)
    }
}

/// 原型 .chip
struct V3Chip<Label: View>: View {
    var on: Bool
    var action: () -> Void
    @ViewBuilder var label: Label
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) { label }
                .font(.v3(13, weight: .medium))
                .foregroundStyle(on ? Color.white : V3.label)
                .padding(.horizontal, 11).padding(.vertical, 3)
                .frame(minHeight: 28)
                .background(on ? V3.tint : V3.fill3, in: Capsule())
                .v3TapArea(vertical: 8)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// 空态卡片（G-32）：居中白卡、圆角 28
struct V3EmptyCard<Actions: View>: View {
    var icon: String
    var title: LocalizedStringKey
    var message: LocalizedStringKey
    var width: CGFloat = 460
    @ViewBuilder var actions: Actions
    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: icon).font(.v3(46)).foregroundStyle(V3.tint)
            Text(title).font(.title3.weight(.semibold)).padding(.top, 8)
            Text(message).font(.subheadline).foregroundStyle(V3.label2).multilineTextAlignment(.center)
                .padding(.top, 8).padding(.bottom, 18)
            actions
        }
        .padding(.horizontal, 30).padding(.vertical, 34)
        .frame(maxWidth: width)
        .background(V3.cell, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: .black.opacity(0.08), radius: 20, y: 10)
    }
}
