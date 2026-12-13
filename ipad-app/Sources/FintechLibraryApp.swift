import SwiftUI
import UIKit

/// 文档类型打开（Open in …）在部分系统版本走 AppDelegate，另一部分只走 SwiftUI scene，
/// 两个入口都汇入 IncomingPDFs 队列并去重。
final class OpenInAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     open url: URL,
                     options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        guard url.isFileURL else { return false }
        Task { @MainActor in IncomingPDFs.shared.accept([url]) }
        return true
    }
}

@main
struct FintechLibraryApp: App {
    @UIApplicationDelegateAdaptor(OpenInAppDelegate.self) private var appDelegate
    @State private var store = LibraryStore()
    @AppStorage("appTheme") private var themeRaw = ThemeMode.system.rawValue
    @Environment(\.scenePhase) private var scenePhase

    init() {
        UITextView.appearance().tintColor = UIColor(Ink.gold)
        UITextField.appearance().tintColor = UIColor(Ink.gold)
        #if DEBUG
        // UI 测试钩子：模拟从其他 App 选择「用学术骇客打开」；
        // FLIB_OPEN_IN_DELAY 用于投递到已启动的 App，覆盖「运行中收到文件」路径
        if let path = ProcessInfo.processInfo.environment["FLIB_OPEN_IN_PDF"], !path.isEmpty {
            let url = URL(fileURLWithPath: path)
            let delay = Double(ProcessInfo.processInfo.environment["FLIB_OPEN_IN_DELAY"] ?? "") ?? 0
            Task { @MainActor in
                if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
                IncomingPDFs.shared.accept([url])
            }
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            AppShell()
                .environment(store)
                .tint(V3.tint)
                .preferredColorScheme(ThemeMode(rawValue: themeRaw)?.colorScheme)
                .onChange(of: scenePhase) { old, phase in
                    if phase == .background { store.flushNow() }
                    // 另一台设备可能在此期间更新过知识层
                    if phase == .active && old != .active && store.isICloudRoot { store.knowledge.refreshFromDisk() }
                }
        }
    }
}
