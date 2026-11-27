import SwiftUI
import UIKit

@main
struct FintechLibraryApp: App {
    @State private var store = LibraryStore()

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
        }
    }
}
