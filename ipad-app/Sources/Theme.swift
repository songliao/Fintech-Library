import SwiftUI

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

enum Ink {
    static let bg0 = Color(hex: 0x0a0e16)
    static let bg1 = Color(hex: 0x0f141e)
    static let bg2 = Color(hex: 0x151b28)
    static let bg3 = Color(hex: 0x1c2333)
    static let line = Color(hex: 0x94a3be).opacity(0.13)
    static let lineStrong = Color(hex: 0x94a3be).opacity(0.28)
    static let ink = Color(hex: 0xe9e4d8)
    static let inkDim = Color(hex: 0xc6c2b6)
    static let muted = Color(hex: 0x8b93a7)
    static let faint = Color(hex: 0x616a80)
    static let gold = Color(hex: 0xd7a548)
    static let goldDeep = Color(hex: 0xb98a2e)
    static let goldSoft = Color(hex: 0xd7a548).opacity(0.12)
    static let cyan = Color(hex: 0x6fb9c6)
    static let blue = Color(hex: 0x7f9cd0)
    static let violet = Color(hex: 0x9b87c9)
    static let magenta = Color(hex: 0xc47fa8)
    static let green = Color(hex: 0x79c08d)
    static let red = Color(hex: 0xe07070)
    static let amber = Color(hex: 0xd9a054)

    static let paper = Color(hex: 0xefe9db)
    static let paperInk = Color(hex: 0x33291d)

    static let shadow = Color(hex: 0x04060a).opacity(0.5)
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
                    colors: [Color(hex: 0xe0b258), Color(hex: 0xc9973b)],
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