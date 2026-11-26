import SwiftUI
import UIKit

@main
struct FintechLibraryApp: App {
    @State private var store = LibraryStore()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        UIScrollView.appearance().indicatorStyle = .white
        UITextView.appearance().tintColor = UIColor(Ink.gold)
        UITextField.appearance().tintColor = UIColor(Ink.gold)
    }

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environment(store)
                .preferredColorScheme(.dark)
                .tint(Ink.gold)
                .onChange(of: scenePhase) { phase in
                    // 回前台时若 iCloud 引擎未建（如登录后），重新评估
                    if phase == .active { CloudSyncManager.shared.applicationBecameActive() }
                }
        }
    }
}
