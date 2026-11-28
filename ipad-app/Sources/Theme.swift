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

    static let bg0 = dynamic(dark: 0x0b111a, light: 0xf3eee4)
    static let bg1 = dynamic(dark: 0x111a26, light: 0xfffcf6)
    static let bg2 = dynamic(dark: 0x172230, light: 0xf8f2e8)
    static let bg3 = dynamic(dark: 0x202d3e, light: 0xeee5d5)

    static let line = dynamic(dark: 0x9cacc4, light: 0x75664e).opacity(0.16)
    static let lineStrong = dynamic(dark: 0x9cacc4, light: 0x75664e).opacity(0.32)

    static let ink = dynamic(dark: 0xf1ede3, light: 0x202b33)
    static let inkDim = dynamic(dark: 0xd0cbc0, light: 0x47535a)
    static let muted = dynamic(dark: 0x9ba6b9, light: 0x6c746f)
    static let faint = dynamic(dark: 0x79869b, light: 0x8b8d82)

    static let gold = dynamic(dark: 0xe0b35b, light: 0x956512)
    static let goldDeep = dynamic(dark: 0xc7973e, light: 0x7d5310)
    static let goldSoft = dynamic(dark: 0xe0b35b, light: 0x956512).opacity(0.12)

    static let cyan = dynamic(dark: 0x70c5c2, light: 0x0e7475)
    static let blue = dynamic(dark: 0x8aa9de, light: 0x3d5f9c)
    static let violet = dynamic(dark: 0xaa95d8, light: 0x68539a)
    static let magenta = dynamic(dark: 0xd08fb6, light: 0x9e4c79)
    static let green = dynamic(dark: 0x83ca98, light: 0x2e7a4d)
    static let red = dynamic(dark: 0xee8580, light: 0xb43d3d)
    static let amber = dynamic(dark: 0xe0aa61, light: 0x9c6100)

    static let shadow = dynamic(dark: 0x02060b, light: 0x665438).opacity(0.18)
}

enum Serif {
    static func font(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
}

enum Design {
    static let contentWidth: CGFloat = 1320
    static let sidebarWidth: CGFloat = 252
    static let readerWidth: CGFloat = 960
}

struct CardSurface: ViewModifier {
    var radius: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .background(Ink.bg1, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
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
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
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
            .background(Ink.cyan.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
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
            .background(Ink.bg3, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Ink.line, lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
