import SwiftUI
import Network

/// T-X8 网络状态。未知时按在线处理，避免启动瞬间闪出离线提示。
@MainActor
@Observable
final class Connectivity {
    static let shared = Connectivity()
    private(set) var isOffline = false
    @ObservationIgnored private let monitor = NWPathMonitor()

    private init() {
        #if DEBUG
        // UI 测试钩子：FLIB_OFFLINE=1 固定为离线
        if ProcessInfo.processInfo.environment["FLIB_OFFLINE"] == "1" {
            isOffline = true
            return
        }
        #endif
        monitor.pathUpdateHandler = { path in
            let offline = path.status == .unsatisfied
            Task { @MainActor in
                if Connectivity.shared.isOffline != offline { Connectivity.shared.isOffline = offline }
            }
        }
        monitor.start(queue: DispatchQueue(label: "connectivity"))
    }
}

/// 离线提示条：iPad 在顶部居中（距顶 46），iPhone 在底部工具栏上方（距底 98）
struct OfflineBanner: View {
    var phone = false
    var body: some View {
        if Connectivity.shared.isOffline {
            HStack(spacing: 8) {
                Image(systemName: "moon")
                Text("Offline · Cached content is still available, but AI features are not")
            }
            .font(.v3(phone ? 12.5 : 14, weight: .medium))
            .foregroundStyle(V3.label)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, phone ? 12 : 16).padding(.vertical, 8)
            .frame(minHeight: 40)
            .v3Glass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.horizontal, 12)
            .allowsHitTesting(false)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("offline-banner")
        }
    }
}
