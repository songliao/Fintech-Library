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
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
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

/// 主题色板：深色为墨夜，浅色取「纸面」纸质感（#efe9db 底 / #33291d 墨字）。
/// 全部为动态色，随系统/用户外观自动切换。
enum Ink {
    static func dynamic(dark: UInt32, light: UInt32) -> Color {
        Color(UIColor { trait in
            UIColor(hex: trait.userInterfaceStyle == .dark ? dark : light)
        })
    }

    // 背景三阶（浅色 = 纸面由深到浅的三个层级）
    static let bg0 = dynamic(dark: 0x0a0e16, light: 0xf2ebdb)
    static let bg1 = dynamic(dark: 0x0f141e, light: 0xede4cf)
    static let bg2 = dynamic(dark: 0x151b28, light: 0xe7dcc2)
    static let bg3 = dynamic(dark: 0x1c2333, light: 0xdfd0b0)

    static let line = dynamic(dark: 0x94a3be, light: 0x8a7350).opacity(0.14)
    static let lineStrong = dynamic(dark: 0x94a3be, light: 0x8a7350).opacity(0.3)

    // 文字
    static let ink = dynamic(dark: 0xe9e4d8, light: 0x33291d)
    static let inkDim = dynamic(dark: 0xc6c2b6, light: 0x544634)
    static let muted = dynamic(dark: 0x8b93a7, light: 0x7c6e59)
    static let faint = dynamic(dark: 0x616a80, light: 0x9c8e75)

    // 金色（浅色下压深保证对比度）
    static let gold = dynamic(dark: 0xd7a548, light: 0xa87818)
    static let goldDeep = dynamic(dark: 0xb98a2e, light: 0x8f6614)
    static let goldSoft = dynamic(dark: 0xd7a548, light: 0xa87818).opacity(0.12)

    // 语义色
    static let cyan = dynamic(dark: 0x6fb9c6, light: 0x0e7c86)
    static let blue = dynamic(dark: 0x7f9cd0, light: 0x3f5f9e)
    static let violet = dynamic(dark: 0x9b87c9, light: 0x6b57a0)
    static let magenta = dynamic(dark: 0xc47fa8, light: 0xa24f80)
    static let green = dynamic(dark: 0x79c08d, light: 0x2e7d4f)
    static let red = dynamic(dark: 0xe07070, light: 0xb23c3c)
    static let amber = dynamic(dark: 0xd9a054, light: 0xa86800)

    static let shadow = dynamic(dark: 0x04060a, light: 0x6b5c3e).opacity(0.3)
}

enum Serif {
    static func font(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
}

struct CardSurface: ViewModifier {
    var radius: CGFloat = 12
    func body(content: Content) -> some View {
        content
            .background(Ink.bg2, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Ink.line, lineWidth: 1)
            )
    }
}

extension View {
    func cardSurface(radius: CGFloat = 12) -> some View { modifier(CardSurface(radius: radius)) }
}

struct GoldButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Color(hex: 0x241c0c))
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(
                LinearGradient(
                    colors: [Ink.gold, Ink.goldDeep],
                    startPoint: .top, endPoint: .bottom
                ),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .opacity(configuration.isPressed ? 0.82 : 1)
    }
}

struct CyanButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Ink.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(Ink.cyan.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Ink.cyan.opacity(0.35), lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct QuietButtonStyle: ButtonStyle {
    var tint: Color = Ink.inkDim
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Ink.bg3, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Ink.line, lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
