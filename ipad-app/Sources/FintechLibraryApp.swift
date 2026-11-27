import SwiftUI
import UIKit

@main
struct FintechLibraryApp: App {
    @State private var store = LibraryStore()
    @AppStorage("appTheme") private var themeRaw = ThemeMode.system.rawValue

    init() {
        UITextView.appearance().tintColor = UIColor(Ink.gold)
        UITextField.appearance().tintColor = UIColor(Ink.gold)
    }

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environment(store)
                .tint(Ink.gold)
                .preferredColorScheme(ThemeMode(rawValue: themeRaw)?.colorScheme)
        }
    }
}
