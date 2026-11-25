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
                        Text(Keychain.getToken() == nil ? "未配置" : "已存入本机钥匙串")
                            .foregroundStyle(Keychain.getToken() == nil ? Ink.amber : Ink.green)
                    }
                    Button("保存到钥匙串") {
                        Keychain.setToken(token.trimmingCharacters(in: .whitespaces))
                        saved = true
                        store.toast("Token 已保存到本机钥匙串", kind: .success)
                    }
                    .fontWeight(.semibold)
                    if Keychain.getToken() != nil {
                        Button("清除 token", role: .destructive) {
                            Keychain.setToken("")
                            token = ""
                            store.toast("已清除本机 token", kind: .danger)
                        }
                    }
                } header: {
                    Text("DeepSeek API Token")
                } footer: {
                    Text("Token 只保存在本机钥匙串，仅发往 DeepSeek 官方接口，用于「重新生成」重排；阅读已缓存的重排版不消耗 token。")
                }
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
                        Text("1.0 · iPad 原生 · 本地优先")
                            .foregroundStyle(Ink.muted)
                    }
                } header: {
                    Text("关于")
                } footer: {
                    Text("书库与重排缓存保存在应用沙盒内，离线可用；PDF 阅读与公式渲染均在本机完成。")
                }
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
}