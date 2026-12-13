import SwiftUI

/// 提示条（原型 .toast）：玻璃胶囊，图标与文字同色；带撤销时右侧为 tint 色「撤销」
struct ToastView: View {
    let toast: Toast
    var body: some View {
        HStack(spacing: 8) {
            if let icon = toast.icon ?? defaultIcon {
                Image(systemName: icon).accessibilityHidden(true)
            }
            Text(toast.msg)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if let undo = toast.undo {
                Button(action: undo) { Text("Undo").v3TapArea(vertical: 13, horizontal: 10) }
                    .buttonStyle(.plain)
                    .fontWeight(.semibold)
                    .foregroundStyle(V3.tint)
            }
        }
        .font(.v3(15, weight: .medium, upTo: .accessibility2))
        .foregroundStyle(V3.label)
        .padding(.horizontal, 18).padding(.vertical, 10)
        .v3Glass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 12)
    }

    /// 失败类提示保留警示图标；普通提示与原型一致，不带图标
    private var defaultIcon: String? {
        toast.kind == .danger && toast.undo == nil ? "exclamationmark.circle" : nil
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
