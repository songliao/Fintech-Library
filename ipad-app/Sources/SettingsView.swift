import SwiftUI

struct SettingsView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var token = Keychain.getToken() ?? ""
    @State private var model = UserDefaults.standard.string(forKey: "deepseekModel") ?? "deepseek-flash"
    @State private var reveal = false
    @State private var saved = false
    @State private var showReuploadConfirm = false
    private var sync: CloudSyncManager { CloudSyncManager.shared }

    var body: some View {
        NavigationStack {
            Form {
                iCloudSection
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
        .confirmationDialog("重新上传全部到 iCloud？", isPresented: $showReuploadConfirm, titleVisibility: .visible) {
            Button("重新上传全部", role: .destructive) {
                sync.reuploadEverything()
                store.toast("已开始全量重新上传", kind: .success)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("把本机整个资料库（文献、PDF、重排缓存、视图）重新入队上传到 iCloud。适用于换机后云端内容缺失的恢复，云端重复内容会自动合并。")
        }
        .presentationDetents([.medium, .large])
    }

    private var iCloudSection: some View {
        Section {
            HStack {
                Image(systemName: syncIcon)
                    .foregroundStyle(syncColor)
                Text("iCloud 同步")
                Spacer()
                Text(sync.phase.rawValue)
                    .foregroundStyle(Ink.muted)
            }
            if sync.phase == .idle, let last = sync.lastSync {
                HStack {
                    Text("上次同步")
                    Spacer()
                    Text(fmtDate(last))
                        .foregroundStyle(Ink.muted)
                }
            }
            if sync.phase == .error, let err = sync.lastError {
                Text(err)
                    .font(.system(size: 12))
                    .foregroundStyle(Ink.amber)
            }
            Button("立即同步") { sync.syncNow() }
                .disabled(sync.phase == .working)
            if sync.phase == .error, let err = sync.lastError {
                Text(err)
                    .font(.system(size: 12))
                    .foregroundStyle(Ink.amber)
            }
            Button(role: .destructive) {
                showReuploadConfirm = true
            } label: {
                Label("重新上传全部到 iCloud", systemImage: "square.and.arrow.up.on.square")
            }
            if !sync.syncLog.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("同步事件")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Ink.faint)
                    ForEach(Array(sync.syncLog.enumerated().reversed()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 10.5).monospaced())
                            .foregroundStyle(Ink.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } header: {
            Text("iCloud 同步")
        } footer: {
            Text("文献（含 PDF 原文与重排缓存）与保存视图通过你的 iCloud 私有数据库，在登录同一 Apple ID 的设备间同步。需开启 iCloud 并登录；数据不经任何第三方服务器。")
        }
    }

    private var syncIcon: String {
        switch sync.phase {
        case .idle: return "checkmark.icloud"
        case .working: return "arrow.triangle.2.circlepath.icloud"
        case .noAccount: return "icloud.slash"
        case .error: return "exclamationmark.icloud"
        case .off: return "icloud"
        }
    }

    private var syncColor: Color {
        switch sync.phase {
        case .idle: return Ink.green
        case .working: return Ink.gold
        case .noAccount, .error: return Ink.amber
        case .off: return Ink.muted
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
                Text(Keychain.getToken() == nil ? "未配置" : "已存入本机钥匙串")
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
            Text("Token 只保存在本机钥匙串，仅发往 DeepSeek 官方接口，用于「重新生成」重排；阅读已缓存的重排版不消耗 token。Token 不参与 iCloud 同步。")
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
                Text("1.1 · iPad 原生 · 本地优先 · iCloud 同步")
                    .foregroundStyle(Ink.muted)
            }
        } header: {
            Text("关于")
        } footer: {
            Text("书库与重排缓存保存在应用沙盒内，离线可用；PDF 阅读与公式渲染均在本机完成。")
        }
    }
}
