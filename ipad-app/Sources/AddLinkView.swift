import SwiftUI
import UIKit

/// 从链接导入（G-06，基线 ix-atlas-ipad-linkimport）：取消 / 导入 + 一个输入框。
/// 点「导入」后抓取正文并离线保存为一篇文献，进入「待整理」。
struct AddLinkView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var urlText = ""
    @State private var busy = false
    @State private var errorText: String?
    @State private var task: Task<Void, Never>?
    @FocusState private var focused: Bool

    private var trimmed: String { urlText.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text("Import from link").font(.headline).accessibilityAddTraits(.isHeader)
                HStack {
                    headButton("Cancel") {
                        task?.cancel()
                        dismiss()
                    }
                    Spacer()
                    if busy {
                        ProgressView().frame(minWidth: 44, minHeight: 44)
                    } else {
                        headButton("Import", bold: true, action: run)
                            .disabled(trimmed.isEmpty)
                            .opacity(trimmed.isEmpty ? 0.4 : 1)
                    }
                }
            }
            .padding(.horizontal, 20).padding(.top, 8)
            VStack(alignment: .leading, spacing: 10) {
                TextField("Paste a WeChat article or web page link", text: $urlText)
                    .focused($focused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .submitLabel(.go)
                    .onSubmit(run)
                    .font(.v3(16))
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .background(V3.fill3, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .disabled(busy)
                if let errorText {
                    Text(errorText).font(.footnote).foregroundStyle(V3.red)
                } else {
                    Text("The title, author, date, text and images are saved for offline use, and the paper goes to Inbox.")
                        .font(.footnote).foregroundStyle(V3.label2)
                }
            }
            .padding(.horizontal, 20).padding(.top, 4)
            Spacer(minLength: 0)
        }
        .background(V3.grouped.ignoresSafeArea())
        .frame(idealWidth: 560, idealHeight: 300)
        .modifier(FittedSheet())
        .onAppear {
            focused = true
            #if DEBUG
            // UI 测试钩子：用本地 HTML 文件模拟一次公众号文章抓取
            if let path = ProcessInfo.processInfo.environment["FLIB_WEB_IMPORT_FIXTURE"], !path.isEmpty {
                urlText = "https://mp.weixin.qq.com/s/fixture-article"
            }
            #endif
        }
    }

    private func headButton(_ title: LocalizedStringKey, bold: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.v3(16, weight: bold ? .semibold : .regular)).foregroundStyle(V3.tint)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func run() {
        guard !busy, !trimmed.isEmpty else { return }
        errorText = nil
        busy = true
        task = Task { @MainActor in
            defer { busy = false }
            do {
                let article = try await WebImporter.fetch(trimmed)
                guard !Task.isCancelled else { return }
                store.importWebArticle(article)
                dismiss()
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}

/// iPad 上按内容理想尺寸显示（560 × 300）；iPhone 为全高底部表单
struct FittedSheet: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18, *), UIDevice.current.userInterfaceIdiom == .pad {
            content.presentationSizing(.fitted)
        } else {
            content.presentationDetents([.large])
        }
    }
}
