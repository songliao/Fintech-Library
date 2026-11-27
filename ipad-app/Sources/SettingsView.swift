import SwiftUI

struct SettingsView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var token = Keychain.getToken() ?? ""
    @State private var model = UserDefaults.standard.string(forKey: "deepseekModel") ?? "deepseek-flash"
    @State private var reveal = false
    @State private var saved = false

    var body: some View {
        NavigationStack {
            Form {
                storageSection
                tokenSection
                modelSection
                aboutSection
            }
            .scrollContentBackground(.hidden)
            .background(Ink.bg1)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var storageSection: some View {
        Section {
            HStack {
                Image(systemName: store.isICloudRoot ? "icloud" : "internaldrive")
                    .foregroundStyle(store.isICloudRoot ? Ink.green : Ink.amber)
                Text("存储位置")
                Spacer()
                Text(store.isICloudRoot ? "iCloud Drive" : "仅本机（iCloud 不可用）")
                    .foregroundStyle(Ink.muted)
            }
            HStack {
                Text("文献数据")
                Spacer()
                Text("\(store.data.order.count) 篇 · \(fmtBytes(store.totalBytes))")
                    .foregroundStyle(Ink.muted)
            }
            HStack {
                Text("重排缓存")
                Spacer()
                Text("\(store.aiMeta.count) 篇")
                    .foregroundStyle(Ink.muted)
            }
        } header: {
            Text("存储")
        } footer: {
            Text(store.isICloudRoot
                ? "整个资料库（文献、PDF、重排缓存）存放于 iCloud Drive 的「Fintech Library」文件夹（App 已更名学术骇客，文件夹名不变），登录同一 Apple ID 的设备间自动同步；也可在「文件」App 中直接查看。"
                : "iCloud Drive 当前不可用，资料库暂存本机；下次在 iCloud 可用时启动，会自动并入 iCloud。")
        }
    }

    private var tokenSection: some View {
        Section {
            HStack {
                if reveal {
                    TextField("sk-…", text: $token)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } else {
                    SecureField("sk-…", text: $token)
                }
                Button {
                    reveal.toggle()
                } label: {
                    Image(systemName: reveal ? "eye.slash" : "eye")
                        .foregroundStyle(Ink.muted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(reveal ? "隐藏 token" : "显示 token")
            }
            HStack {
                Text("状态")
                Spacer()
                Text(Keychain.getToken() == nil ? "未配置" : "已保存到本机")
                    .foregroundStyle(Keychain.getToken() == nil ? Ink.amber : Ink.green)
            }
            Button("保存 Token") {
                if let err = Keychain.setToken(token.trimmingCharacters(in: .whitespaces)) {
                    store.toast(err, kind: .danger)
                } else {
                    saved = true
                    store.toast("Token 已保存", kind: .success)
                }
            }
            .fontWeight(.semibold)
            if Keychain.getToken() != nil {
                Button("清除 token", role: .destructive) {
                    _ = Keychain.setToken("")
                    token = ""
                    store.toast("已清除本机 token", kind: .danger)
                }
            }
        } header: {
            Text("DeepSeek API Token")
        } footer: {
            Text("Token 只保存在本机（不随 iCloud 同步），仅发往 DeepSeek 官方接口，用于「重新生成」重排；阅读已缓存的重排版不消耗 token。Token 不参与 iCloud 同步。")
        }
    }

    private var modelSection: some View {
        Section {
            TextField("模型", text: $model)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onChange(of: model) { _, new in
                    UserDefaults.standard.set(new, forKey: "deepseekModel")
                }
            HStack {
                Text("接口地址")
                Spacer()
                Text("https://api.deepseek.com")
                    .foregroundStyle(Ink.muted)
                    .font(.system(size: 13).monospaced())
            }
        } header: {
            Text("模型")
        } footer: {
            Text("接口地址固定为 DeepSeek 官方，不可修改。")
        }
    }

    private var aboutSection: some View {
        Section {
            HStack {
                Text("文献数据")
                Spacer()
                Text("\(store.data.order.count) 篇 · \(fmtBytes(store.totalBytes))")
                    .foregroundStyle(Ink.muted)
            }
            HStack {
                Text("重排缓存")
                Spacer()
                Text("\(store.aiMeta.count) 篇")
                    .foregroundStyle(Ink.muted)
            }
            HStack {
                Text("版本")
                Spacer()
                Text("Scholar Hacker 1.3 · 学术骇客")
                    .foregroundStyle(Ink.muted)
            }
        } header: {
            Text("关于")
        } footer: {
            Text("书库与重排缓存保存在应用沙盒内，离线可用；PDF 阅读与公式渲染均在本机完成。")
        }
    }
}
