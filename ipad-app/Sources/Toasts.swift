import SwiftUI

struct ToastView: View {
    let toast: Toast
    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(toast.msg)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(Ink.ink)
                .lineLimit(2)
            if let undo = toast.undo {
                Button("撤销") {
                    undo()
                }
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Ink.gold)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(Ink.bg2.opacity(0.96), in: Capsule())
        .overlay(Capsule().strokeBorder(Ink.lineStrong, lineWidth: 1))
        .shadow(color: Ink.shadow, radius: 18, y: 8)
    }
    private var color: Color {
        switch toast.kind {
        case .info: return Ink.cyan
        case .danger: return Ink.red
        case .success: return Ink.green
        }
    }
}

struct ToastStack: View {
    let toasts: [Toast]
    var body: some View {
        VStack(spacing: 8) {
            ForEach(toasts) { ToastView(toast: $0) }
        }
        .padding(.bottom, 24)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}