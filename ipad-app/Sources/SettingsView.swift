import SwiftUI

struct SettingsView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var showsDone = true
    @AppStorage("appTheme") private var themeRaw = ThemeMode.system.rawValue

    // AI 服务商
    @State private var provider: AIProvider = AIService.provider
    @State private var token = Keychain.token(for: AIService.provider.rawValue) ?? ""
    @State private var model = AIService.model
    @State private var reveal = false
    @State private var testing = false
    @State private var testResult: (ok: Bool, msg: String)?

    var body: some View {
        NavigationStack {
            Form {
                appearanceSection
                providerSection
                storageSection
                aboutSection
            }
            .scrollContentBackground(.hidden)
            .background(Ink.bg1)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showsDone {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("完成") { dismiss() }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - 外观

    private var appearanceSection: some View {
        Section {
            Picker("外观", selection: $themeRaw) {
                ForEach(ThemeMode.allCases) { mode in
                    Text(mode.label).tag(mode.rawValue)
                }
            }
            .pickerStyle(.segmented)
        } header: {
            Text("外观")
        }
    }

    // MARK: - AI 服务商

    private var providerSection: some View {
        Section {
            ForEach(AIProvider.allCases) { p in
                Button {
                    selectProvider(p)
                } label: {
                    HStack(spacing: 10) {
                        Image(p.iconAsset)
                            .resizable()
                            .frame(width: 24, height: 24)
                        Text(p.displayName)
                            .foregroundStyle(Ink.ink)
                        Spacer()
                        if provider == p {
                            Image(systemName: "checkmark")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Ink.gold)
                        }
                    }
                }
            }
            Picker("模型", selection: $model) {
                ForEach(provider.models, id: \.self) { m in
                    Text(m).tag(m)
                }
            }
            .onChange(of: model) { _, new in
                UserDefaults.standard.set(new, forKey: "aiModel.\(provider.rawValue)")
            }
            HStack {
                if reveal {
                    TextField("API Key", text: $token)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } else {
                    SecureField("API Key", text: $token)
                }
                Button {
                    reveal.toggle()
                } label: {
                    Image(systemName: reveal ? "eye.slash" : "eye")
                        .foregroundStyle(Ink.muted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(reveal ? "隐藏 API Key" : "显示 API Key")
            }
            HStack {
                Button("保存 API Key") {
                    if let err = Keychain.setToken(token.trimmingCharacters(in: .whitespaces), for: provider.rawValue) {
                        store.toast(err, kind: .danger)
                    } else {
                        store.toast("\(provider.displayName) API Key 已保存", kind: .success)
                    }
                }
                .fontWeight(.semibold)
                Spacer()
                Button {
                    runConnectionTest()
                } label: {
                    if testing {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("联通测试", systemImage: "antenna.radiowaves.left.and.right")
                    }
                }
                .disabled(token.trimmingCharacters(in: .whitespaces).isEmpty || testing)
            }
            if let r = testResult {
                Label(r.msg, systemImage: r.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: 12.5))
                    .foregroundStyle(r.ok ? Ink.green : Ink.amber)
            }
        } header: {
            Text("AI 服务商")
        }
    }

    private func selectProvider(_ p: AIProvider) {
        guard p != provider else { return }
        provider = p
        UserDefaults.standard.set(p.rawValue, forKey: "aiProvider")
        token = Keychain.token(for: p.rawValue) ?? ""
        model = UserDefaults.standard.string(forKey: "aiModel.\(p.rawValue)") ?? p.defaultModel
        testResult = nil
    }

    private func runConnectionTest() {
        let key = token.trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else { return }
        testing = true
        testResult = nil
        let p = provider, m = model
        Task { @MainActor in
            defer { testing = false }
            do {
                let reply = try await AIService.testConnection(provider: p, model: m, token: key)
                testResult = (true, "连接成功 · \(p.displayName) · \(m) · 回复：\(reply)")
            } catch {
                testResult = (false, "连接失败：\(error.localizedDescription)")
            }
        }
    }

    // MARK: - 存储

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
        }
    }

    // MARK: - 关于

    private var aboutSection: some View {
        Section {
            HStack {
                Text("版本")
                Spacer()
                Text(Self.versionString)
                    .foregroundStyle(Ink.muted)
                    .font(.system(size: 13).monospacedDigit())
            }
            HStack {
                Text("App")
                Spacer()
                Text("Scholar Hacker · 学术骇客")
                    .foregroundStyle(Ink.muted)
            }
        } header: {
            Text("关于")
        }
    }

    static var versionString: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
    }
}
