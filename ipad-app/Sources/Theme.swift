import SwiftUI
import UIKit

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xff) / 255,
            green: Double((hex >> 8) & 0xff) / 255,
            blue: Double(hex & 0xff) / 255,
            opacity: 1
        )
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xff) / 255,
            green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255,
            alpha: 1
        )
    }
}

/// 应用外观模式
enum ThemeMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return String(localized: "Follow system")
        case .light: return String(localized: "Light")
        case .dark: return String(localized: "Dark")
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    static var current: ThemeMode {
        ThemeMode(rawValue: UserDefaults.standard.string(forKey: "appTheme") ?? "") ?? .system
    }
}

/// 界面色板。
/// 背景、文字、分隔线一律使用系统语义色：自动适配浅色/深色、
/// 「增强对比度」与「降低透明度」等辅助功能设置。
/// 仅强调色保留品牌动态色。
enum Ink {
    static func dynamic(dark: UInt32, light: UInt32) -> Color {
        Color(UIColor { trait in
            UIColor(hex: trait.userInterfaceStyle == .dark ? dark : light)
        })
    }

    static let bg0 = Color(uiColor: .systemGroupedBackground)
    static let bg1 = Color(uiColor: .secondarySystemGroupedBackground)
    static let bg2 = Color(uiColor: .tertiarySystemGroupedBackground)
    static let bg3 = Color(uiColor: .systemFill)

    static let line = Color(uiColor: .separator).opacity(0.65)
    static let lineStrong = Color(uiColor: .separator)

    static let ink = Color.primary
    static let inkDim = Color.secondary
    static let muted = Color.secondary
    static let faint = Color(uiColor: .tertiaryLabel)

    /// 主强调色：V3 统一为靛紫（TODO-V3 §3.2，浅 #5E5CE6 / 深 #7D7AFF），不再出现金色。
    /// 名称沿用旧色板，避免全工程机械改名。
    static let gold = dynamic(dark: 0x7d7aff, light: 0x5e5ce6)
    /// 主要按钮填充色：两种外观下与白色文字均满足 4.5:1 对比度
    static let goldFill = dynamic(dark: 0x5e5ce6, light: 0x5452d6)
    static let goldDeep = dynamic(dark: 0x6d6af0, light: 0x4b49c8)
    static let goldSoft = dynamic(dark: 0x7d7aff, light: 0x5e5ce6).opacity(0.13)

    static let cyan = dynamic(dark: 0x70c5c2, light: 0x0e7475)
    static let blue = dynamic(dark: 0x8aa9de, light: 0x3d5f9c)
    static let violet = dynamic(dark: 0xaa95d8, light: 0x68539a)
    static let magenta = dynamic(dark: 0xd08fb6, light: 0x9e4c79)
    static let green = dynamic(dark: 0x83ca98, light: 0x2e7a4d)
    static let red = dynamic(dark: 0xee8580, light: 0xb43d3d)
    static let amber = dynamic(dark: 0xe0aa61, light: 0x9c6100)

    static let shadow = Color.black.opacity(0.12)
}

enum Serif {
    @MainActor
    static func font(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .v3(size, weight: weight, design: .serif)
    }
}

enum Design {
    /// HIG 最小点击区域
    static let minTap: CGFloat = 44
}

/// 内容卡片：系统分组背景，不加多余描边与投影。
struct CardSurface: ViewModifier {
    var radius: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .background(Ink.bg1, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

extension View {
    func cardSurface(radius: CGFloat = 12) -> some View { modifier(CardSurface(radius: radius)) }
}

// MARK: - Liquid Glass

/// 浮层表面的玻璃材质。iOS 26 使用原生 Liquid Glass，
/// 更早版本退回系统材质，保证内容始终可读。
struct GlassSurface<S: Shape>: ViewModifier {
    var shape: S
    var tint: Color?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(tint ?? Color(uiColor: .secondarySystemBackground), in: shape)
                .overlay(shape.stroke(Ink.lineStrong, lineWidth: 0.5))
        } else if #available(iOS 26, *) {
            if let tint {
                content.glassEffect(.regular.tint(tint), in: shape)
            } else {
                content.glassEffect(.regular, in: shape)
            }
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay(shape.stroke(Ink.lineStrong, lineWidth: 0.5))
        }
    }
}

extension View {
    func glassSurface<S: Shape>(in shape: S, tint: Color? = nil) -> some View {
        modifier(GlassSurface(shape: shape, tint: tint))
    }
}

/// 多个玻璃元素必须放在同一个容器里，才能正确融合并保证渲染性能。
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// 主要操作：优先使用系统玻璃高亮按钮，文字色与按压反馈由系统提供。
extension View {
    @ViewBuilder
    func appProminentAction() -> some View {
        if #available(iOS 26, *) {
            self.buttonStyle(.glassProminent)
                .tint(Ink.goldFill)
                .frame(minHeight: Design.minTap)
        } else {
            self.buttonStyle(.borderedProminent)
                .tint(Ink.goldFill)
                .frame(minHeight: Design.minTap)
        }
    }
}

/// 次要操作按钮的统一外观：44pt 点击区、动态字体、可交互玻璃。
private struct ActionGlassBackground: ViewModifier {
    var tint: Color

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.tint(tint.opacity(0.18)).interactive(), in: Capsule())
        } else {
            content
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Ink.lineStrong, lineWidth: 0.5))
        }
    }
}

private struct ActionSurface: ViewModifier {
    var tint: Color
    var foreground: Color
    var pressed: Bool

    func body(content: Content) -> some View {
        content
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 18)
            .frame(minHeight: Design.minTap)
            .modifier(ActionGlassBackground(tint: tint))
            .opacity(pressed ? 0.72 : 1)
            .contentShape(Capsule())
    }
}

struct CyanButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(ActionSurface(
            tint: Ink.cyan,
            foreground: Ink.cyan,
            pressed: configuration.isPressed
        ))
    }
}

struct QuietButtonStyle: ButtonStyle {
    var tint: Color = Ink.inkDim
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(ActionSurface(
            tint: tint,
            foreground: tint,
            pressed: configuration.isPressed
        ))
    }
}
