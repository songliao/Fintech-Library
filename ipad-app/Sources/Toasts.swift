import SwiftUI

struct ToastView: View {
    let toast: Toast
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
            Text(toast.msg)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Ink.ink)
                .lineLimit(2)
            if let undo = toast.undo {
                Button("撤销") { undo() }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Ink.gold)
                    .frame(minHeight: Design.minTap)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .glassSurface(in: Capsule())
        .shadow(color: Ink.shadow, radius: 12, y: 4)
    }

    private var color: Color {
        switch toast.kind {
        case .info: return Ink.cyan
        case .danger: return Ink.red
        case .success: return Ink.green
        }
    }

    private var symbol: String {
        switch toast.kind {
        case .info: return "info.circle.fill"
        case .danger: return "exclamationmark.circle.fill"
        case .success: return "checkmark.circle.fill"
        }
    }
}

struct ToastStack: View {
    let toasts: [Toast]
    var body: some View {
        GlassGroup(spacing: 8) {
            VStack(spacing: 8) {
                ForEach(toasts) { ToastView(toast: $0) }
            }
        }
        .padding(.bottom, 24)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
