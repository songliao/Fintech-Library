import SwiftUI

struct SettingsView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.colorScheme) private var colorScheme
    var showsDone = true
    @AppStorage("appTheme") private var themeRaw = ThemeMode.system.rawValue

    @State private var provider: AIProvider = AIService.provider
    @State private var token = Keychain.token(for: AIService.provider.rawValue) ?? ""
    @State private var model = AIService.model
    @State private var models: [AIModelOption] = SettingsView.savedModels(for: AIService.provider)
    @State private var customModel = UserDefaults.standard.bool(forKey: "aiCustomModel.\(AIService.provider.rawValue)")
    @State private var reveal = false
    @State private var testing = false
    @State private var fetchingModels = false
    @State private var testResult: (ok: Bool, msg: String)?
    @State private var modelResult: (ok: Bool, msg: String)?
    @State private var modelTask: Task<Void, Never>?
    @State private var showAbout = false

    private var modelIDs: [String] {
        models.isEmpty ? provider.fallbackModels : models.map(\.id)
    }

    var body: some View {
        NavigationStack {
            Form {
                appearanceSection
                providerSection
                aiLayersSection
                storageSection
                aboutSection
            }
            .frame(maxWidth: hSize == .regular ? 860 : .infinity)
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
        } footer: {
            Text("书库、筛选卡片与阅读器会同步适配浅色与深色主题。")
        }
    }

    /// 软件总体层面的 AI 分层：三层各自独立，AI 重排只是排版管线，不占一层。
    private var aiLayersSection: some View {
        Section {
            aiLayerRow("01", name: "AI文献管理员", detail: "分类、归档、基本信息提取")
            aiLayerRow("02", name: "AI投研", detail: "摘要、主要内容与结论归纳")
            aiLayerRow("03", name: "AI翻译", detail: "逐段对照翻译")
        } header: {
            Text("AI 三个层次")
        } footer: {
            Text("导入 PDF 自动完成第一、二层；阅读时按需开启第三层。AI 重排是排版管线，不占一层。")
        }
    }

    private func aiLayerRow(_ number: String, name: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Text(number)
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(Ink.gold)
                .frame(width: 24, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Ink.ink)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Ink.muted)
            }
        }
        .padding(.vertical, 2)
    }

    private var providerSection: some View {
        Section {
            ForEach(AIProvider.allCases) { p in
                Button { selectProvider(p) } label: { providerRow(p) }
            }
            Group {
                if customModel {
                    LabeledContent {
                        TextField("模型 ID", text: $model)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit { persistModel() }
                    } label: {
                        Text("模型")
                    }
                } else {
                    Picker("模型", selection: $model) {
                        ForEach(modelIDs, id: \.self) { id in
                            Text(id).tag(id)
                        }
                    }
                    .onChange(of: model) { _, _ in persistModel() }
                }
                HStack(spacing: 10) {
                    Button(customModel ? "从列表选择" : "手动输入") {
                        customModel.toggle()
                        UserDefaults.standard.set(customModel, forKey: "aiCustomModel.\(provider.rawValue)")
                        if !customModel && !modelIDs.contains(model) {
                            model = modelIDs.first ?? provider.defaultModel
                            persistModel()
                        }
                        modelResult = nil
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Ink.cyan)
                    .frame(minHeight: Design.minTap)
                    Spacer()
                    if fetchingModels {
                        ProgressView().controlSize(.small)
                    } else {
                        Button { fetchModels(saveToken: false) } label: {
                            Label("获取最新模型", systemImage: "arrow.down.circle")
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: Design.minTap)
                        .disabled(token.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                if let result = modelResult {
                    Label(result.msg, systemImage: result.ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(result.ok ? Ink.green : Ink.amber)
                }
                HStack(spacing: 8) {
                    Group {
                        if reveal {
                            TextField("API Key", text: $token)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else {
                            SecureField("API Key", text: $token)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                    }
                    Button { reveal.toggle() } label: {
                        Image(systemName: reveal ? "eye.slash" : "eye")
                            .foregroundStyle(Ink.muted)
                            .frame(width: Design.minTap, height: Design.minTap)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(reveal ? "隐藏 API Key" : "显示 API Key")
                }
                HStack(spacing: 12) {
                    Button("保存 API Key") { saveToken() }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: Design.minTap)
                    Spacer()
                    Button { fetchModels(saveToken: true) } label: {
                        if fetchingModels {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("保存并获取模型", systemImage: "sparkles")
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: Design.minTap)
                    .disabled(token.trimmingCharacters(in: .whitespaces).isEmpty || fetchingModels)
                }
                Button { runConnectionTest() } label: {
                    HStack {
                        Label("联通测试", systemImage: "antenna.radiowaves.left.and.right")
                        Spacer()
                        if testing { ProgressView().controlSize(.small) }
                    }
                }
                .disabled(token.trimmingCharacters(in: .whitespaces).isEmpty || testing || fetchingModels)
                if let result = testResult {
                    Label(result.msg, systemImage: result.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(result.ok ? Ink.green : Ink.amber)
                }
            }
        } header: {
            Text("AI 服务与模型")
        } footer: {
            Text("模型列表从 \(provider.displayName) 官方接口实时获取。若服务商未开放模型目录，可使用手动输入；API Key 仅保存在本机钥匙串。")
        }
    }

    private func providerRow(_ p: AIProvider) -> some View {
        HStack(spacing: 11) {
            Image(p.iconAsset)
                .resizable()
                .frame(width: 25, height: 25)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.displayName)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Ink.ink)
                Text(p == .deepseek ? "DeepSeek 官方 API" : "智谱开放平台官方 API")
                    .font(.caption)
                    .foregroundStyle(Ink.muted)
            }
            Spacer()
            if provider == p {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Ink.gold)
            }
        }
    }

    private func selectProvider(_ p: AIProvider) {
        guard p != provider else { return }
        modelTask?.cancel()
        provider = p
        fetchingModels = false
        UserDefaults.standard.set(p.rawValue, forKey: "aiProvider")
        token = Keychain.token(for: p.rawValue) ?? ""
        model = UserDefaults.standard.string(forKey: "aiModel.\(p.rawValue)") ?? p.defaultModel
        models = SettingsView.savedModels(for: p)
        customModel = UserDefaults.standard.bool(forKey: "aiCustomModel.\(p.rawValue)")
        testResult = nil
        modelResult = nil
    }

    private func persistModel() {
        let value = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        model = value
        UserDefaults.standard.set(value, forKey: "aiModel.\(provider.rawValue)")
    }

    private func saveToken() {
        let key = token.trimmingCharacters(in: .whitespacesAndNewlines)
        token = key
        if let error = Keychain.setToken(key, for: provider.rawValue) {
            store.toast(error, kind: .danger)
        } else {
            store.toast("\(provider.displayName) API Key 已保存", kind: .success)
        }
    }

    private func fetchModels(saveToken: Bool) {
        let key = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        if saveToken {
            if let error = Keychain.setToken(key, for: provider.rawValue) {
                modelResult = (false, error)
                return
            }
            token = key
        }
        let p = provider
        fetchingModels = true
        modelResult = nil
        modelTask?.cancel()
        modelTask = Task { @MainActor in
            do {
                let options = try await AIService.fetchModels(provider: p, token: key)
                let ids = options.map(\.id)
                models = options
                UserDefaults.standard.set(ids, forKey: "aiModels.\(p.rawValue)")
                if !ids.contains(model) {
                    model = ids.contains(p.defaultModel) ? p.defaultModel : ids[0]
                    persistModel()
                }
                customModel = false
                UserDefaults.standard.set(false, forKey: "aiCustomModel.\(p.rawValue)")
                modelResult = (true, "已获取 \(ids.count) 个可用模型，当前使用 \(model)")
                store.toast("\(p.displayName) 模型目录已更新", kind: .success)
            } catch is CancellationError {
                return
            } catch {
                modelResult = (false, error.localizedDescription)
            }
            fetchingModels = false
        }
    }

    private func runConnectionTest() {
        let key = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !currentModel.isEmpty else { return }
        testing = true
        testResult = nil
        let p = provider
        Task { @MainActor in
            defer { testing = false }
            do {
                let reply = try await AIService.testConnection(provider: p, model: currentModel, token: key)
                testResult = (true, "连接成功 · \(currentModel) · 回复：\(reply)")
            } catch {
                testResult = (false, "连接失败：\(error.localizedDescription)")
            }
        }
    }

    private var storageSection: some View {
        Section {
            HStack {
                Image(systemName: store.isICloudRoot ? "icloud" : "internaldrive")
                    .foregroundStyle(store.isICloudRoot ? Ink.green : Ink.amber)
                Text("存储位置")
                Spacer()
                Text(store.isICloudRoot ? "iCloud Drive" : "仅本机")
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

    private var aboutSection: some View {
        Section {
            Button { showAbout = true } label: {
                HStack(spacing: 11) {
                    Image(systemName: "info.circle.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Ink.cyan)
                        .frame(width: 24)
                    Text("关于")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Ink.ink)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Ink.faint)
                }
                .frame(minHeight: Design.minTap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关于")
            .sheet(isPresented: $showAbout) { aboutSheet }
        }
    }

    private var aboutSheet: some View {
        VStack(spacing: 20) {
            Spacer(minLength: 0)

            Image("BrandLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 84, height: 84)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.12), radius: 12, y: 6)

            VStack(spacing: 8) {
                Text("学术骇客")
                    .font(.system(.title, design: .serif).weight(.bold))
                    .foregroundStyle(Ink.ink)
                Text("Scholar Hacker")
                    .font(.body)
                    .foregroundStyle(Ink.muted)
            }

            Text("版本 \(Self.versionString)")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(Ink.faint)

            Text("For My Perpetual & Resonant Love")
                .font(.custom("SnellRoundhand", size: 18, relativeTo: .body))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(Ink.muted)
                .accessibilityLabel("For My Perpetual and Resonant Love")

            Spacer(minLength: 0)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .presentationDetents([.height(340)])
        .presentationDragIndicator(.visible)
    }

    static func savedModels(for provider: AIProvider) -> [AIModelOption] {
        UserDefaults.standard.stringArray(forKey: "aiModels.\(provider.rawValue)")?.map {
            AIModelOption(id: $0, ownedBy: nil)
        } ?? []
    }

    static var versionString: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }
}
