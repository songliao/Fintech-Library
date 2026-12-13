import SwiftUI

/// 设置（G-05 / G-29）：iPad 为居中表单（560 宽、圆角 30），iPhone 为底部全高表单。
/// 首层严格按原型 ix-atlas-ipad-settings：AI 服务、AI 用量、同步与存储、外观、关于；
/// 现有的 Key 录入、模型目录、联通测试收进对应行的下一层。
struct SettingsView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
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
    @State private var hasKey = AIService.currentToken != nil
    @State private var indexBytes: Int64 = 0
    @State private var rebuilding = false

    private var modelIDs: [String] {
        models.isEmpty ? provider.fallbackModels : models.map(\.id)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                head
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        serviceGroup
                        usageGroup
                        storageGroup
                        appearanceGroup
                        aboutGroup
                    }
                    .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
            }
            .background(V3.grouped.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
        .modifier(V3SheetSize(width: 560, height: 820))
        .sheet(isPresented: $showAbout) { aboutSheet }
        .task { indexBytes = await Self.indexSize(store.index) }
        .onAppear { hasKey = AIService.currentToken != nil }
    }

    // MARK: 首层

    private var head: some View {
        ZStack {
            Text("Settings").font(.headline).accessibilityAddTraits(.isHeader)
            HStack {
                Spacer()
                Button { dismiss() } label: {
                    Text("Done").font(.v3(16, weight: .semibold)).foregroundStyle(V3.tint)
                        .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20).padding(.top, 8)
    }

    private var serviceGroup: some View {
        SettingsGroup("AI service") {
            Menu {
                Picker("Provider", selection: Binding(get: { provider }, set: { selectProvider($0) })) {
                    ForEach(AIProvider.allCases) { p in Label(p.displayName, image: p.iconAsset).tag(p) }
                }
            } label: { SettingsRow("Provider", value: Text(verbatim: provider.displayName + " ›")) }
            NavigationLink { keyPage } label: {
                SettingsRow("API Key", value: hasKey ? Text("Saved in keychain ›") : Text("Not set ›").foregroundColor(V3.red))
            }
            NavigationLink { modelPage } label: { SettingsRow("Model", value: Text(verbatim: model + " ›")) }
        }
    }

    private var usageGroup: some View {
        let usage = AIUsage.shared
        let top = max(1, AIUsage.Kind.shown.map { usage.tokens($0) }.max() ?? 1)
        return VStack(alignment: .leading, spacing: 0) {
            SettingsGroup("AI usage · This month (thousand tokens)") {
                ForEach(AIUsage.Kind.shown, id: \.self) { kind in
                    let n = usage.tokens(kind)
                    UsageRow(title: kind.title, value: AIUsage.thousands(n), fraction: Double(n) / Double(top))
                }
                SettingsRow("Total", bold: true, value: Text(verbatim: AIUsage.thousands(usage.total())))
            }
            Text("Viewing cached results uses no tokens.").font(.caption).foregroundStyle(V3.label2)
                .padding(.horizontal, 4).padding(.vertical, 6)
        }
    }

    private var storageGroup: some View {
        SettingsGroup("Sync and storage") {
            SettingsRow("iCloud Drive", value: store.isICloudRoot ? Text("On") : Text("On this device only"))
            Button { rebuildIndex() } label: {
                if rebuilding {
                    SettingsRow("Search index on this device", value: Text(verbatim: "")).overlay(alignment: .trailing) { ProgressView().padding(.trailing, 14) }
                } else {
                    SettingsRow("Search index on this device", value: Text("\(fmtBytes(indexBytes)) · Rebuild ›"))
                }
            }
            .disabled(rebuilding)
        }
    }

    private var appearanceGroup: some View {
        SettingsGroup("Appearance") {
            Menu {
                Picker("Appearance", selection: $themeRaw) {
                    ForEach(ThemeMode.allCases) { mode in Text(mode.label).tag(mode.rawValue) }
                }
            } label: {
                SettingsRow("Appearance", value: Text(verbatim: (ThemeMode(rawValue: themeRaw) ?? .system).label + " ›"))
            }
        }
    }

    private var aboutGroup: some View {
        SettingsGroup("About") {
            Button { showAbout = true } label: {
                SettingsRow("Scholar Hacker", value: Text("Version \(Self.versionString)"))
            }
        }
    }

    /// 清空并重建本机检索索引；完成后刷新占用大小
    private func rebuildIndex() {
        rebuilding = true
        Task { @MainActor in
            let index = store.index
            await Task.detached { index.reset() }.value
            index.scheduleRebuild(store: store)
            while index.isRebuilding { try? await Task.sleep(nanoseconds: 300_000_000) }
            indexBytes = await Self.indexSize(index)
            rebuilding = false
        }
    }

    private static func indexSize(_ index: SearchIndex) async -> Int64 {
        await Task.detached { index.stats().bytes }.value
    }

    // MARK: 下一层：API Key

    private var keyPage: some View {
        Form {
            Section {
                HStack(spacing: 8) {
                    Group {
                        if reveal {
                            TextField("API Key", text: $token)
                        } else {
                            SecureField("API Key", text: $token)
                        }
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    Button { reveal.toggle() } label: {
                        Image(systemName: reveal ? "eye.slash" : "eye")
                            .foregroundStyle(Ink.muted)
                            .frame(width: Design.minTap, height: Design.minTap)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(reveal ? Text("Hide API key") : Text("Show API key"))
                }
                Button("Save API key") { saveToken() }
                    .frame(minHeight: Design.minTap)
                Button { runConnectionTest() } label: {
                    HStack {
                        Label("Test connection", systemImage: "antenna.radiowaves.left.and.right")
                        Spacer()
                        if testing { ProgressView().controlSize(.small) }
                    }
                }
                .disabled(token.trimmingCharacters(in: .whitespaces).isEmpty || testing || fetchingModels)
                if let result = testResult { resultLine(result) }
            } header: {
                Text(verbatim: provider.displayName)
            } footer: {
                Text("Your API key is stored only in this device's keychain.")
            }
        }
        .navigationTitle("API Key")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    // MARK: 下一层：模型

    private var modelPage: some View {
        Form {
            Section {
                if customModel {
                    LabeledContent("Model") {
                        TextField("Model ID", text: $model)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit { persistModel() }
                    }
                } else {
                    Picker("Model", selection: $model) {
                        ForEach(modelIDs.contains(model) ? modelIDs : [model] + modelIDs, id: \.self) { id in
                            Text(verbatim: id).tag(id)
                        }
                    }
                    .onChange(of: model) { _, _ in persistModel() }
                }
                Button(customModel ? "Choose from list" : "Enter manually") {
                    persistModel()
                    customModel.toggle()
                    UserDefaults.standard.set(customModel, forKey: "aiCustomModel.\(provider.rawValue)")
                    if !customModel && !modelIDs.contains(model) {
                        model = modelIDs.first ?? provider.defaultModel
                        persistModel()
                    }
                    modelResult = nil
                }
                .frame(minHeight: Design.minTap)
                Button { fetchModels(saveToken: false) } label: {
                    HStack {
                        Label("Fetch latest models", systemImage: "arrow.down.circle")
                        Spacer()
                        if fetchingModels { ProgressView().controlSize(.small) }
                    }
                }
                .frame(minHeight: Design.minTap)
                .disabled(token.trimmingCharacters(in: .whitespaces).isEmpty || fetchingModels)
                if let result = modelResult { resultLine(result) }
            } header: {
                Text(verbatim: provider.displayName)
            } footer: {
                Text("The model list comes live from the official \(provider.displayName) API. If the provider has no model list, enter a model by hand.")
            }
        }
        .navigationTitle("Model")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .onDisappear { persistModel() }
    }

    private func resultLine(_ result: (ok: Bool, msg: String)) -> some View {
        Label(result.msg, systemImage: result.ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
            .font(.caption)
            .foregroundStyle(result.ok ? Ink.green : Ink.amber)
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
        hasKey = AIService.currentToken != nil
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
            testResult = (false, error)
        } else {
            hasKey = AIService.currentToken != nil
            testResult = (true, String(localized: "\(provider.displayName) API key saved"))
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
                modelResult = (true, String(localized: "\(ids.count) models available. Current model: \(model)"))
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
                testResult = (true, String(localized: "Connected · \(currentModel) · Reply: \(reply)"))
            } catch {
                testResult = (false, String(localized: "Connection failed: \(error.localizedDescription)"))
            }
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
                Text("Scholar Hacker")
                    .font(.system(.title, design: .serif).weight(.bold))
                    .foregroundStyle(Ink.ink)
                Text(verbatim: "Scholar Hacker")
                    .font(.body)
                    .foregroundStyle(Ink.muted)
            }

            Text("Version \(Self.versionString)")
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
        .presentationBackground(V3.grouped)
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

/// 原型 .grp-h + .grp：13 号分组标题 + 圆角 14 的白色分组，行间 0.5pt 分隔线
struct SettingsGroup<Content: View>: View {
    var title: LocalizedStringKey
    @ViewBuilder var content: Content

    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.footnote).foregroundStyle(V3.label2)
                .padding(.horizontal, 4).padding(.top, 18)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { content }
                .buttonStyle(.plain)
                // 每行自带顶部分隔线；整体上移 0.5pt 再裁切，首行的线就不显示
                .padding(.top, -0.5)
                .background(V3.cell)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

/// 行顶部 0.5pt 分隔线
struct SettingsRowChrome: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 14).padding(.vertical, 12)
            .frame(minHeight: 44)
            .overlay(alignment: .top) { Rectangle().fill(V3.separator).frame(height: 0.5) }
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
    }
}

/// 原型 .grp .r：左标题、右侧次要色取值
struct SettingsRow: View {
    var title: LocalizedStringKey
    var bold = false
    var value: Text

    init(_ title: LocalizedStringKey, bold: Bool = false, value: Text) {
        self.title = title
        self.bold = bold
        self.value = value
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.v3(15.5, weight: bold ? .bold : .regular)).foregroundStyle(V3.label)
            Spacer(minLength: 8)
            value.font(.v3(15)).foregroundStyle(V3.label2).multilineTextAlignment(.trailing)
        }
        .modifier(SettingsRowChrome())
    }
}

/// 用量行：名称（118）+ 条形图 + 数值（44）
struct UsageRow: View {
    var title: LocalizedStringKey
    var value: String
    var fraction: Double
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.v3(15.5)).foregroundStyle(V3.label)
                .frame(width: typeSize > .xxLarge ? nil : 118, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(V3.fill3)
                    Capsule().fill(V3.tint).frame(width: geo.size.width * min(1, max(0, fraction)))
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
            Text(verbatim: value).font(.v3(15)).monospacedDigit().foregroundStyle(V3.label2)
                .frame(minWidth: 44, alignment: .trailing)
        }
        .modifier(SettingsRowChrome())
    }
}

extension AIUsage.Kind {
    var title: LocalizedStringKey {
        switch self {
        case .catalog: return "Cataloging and filing"
        case .citation: return "Citation links"
        case .card: return "Card notes"
        case .matrix: return "Matrix"
        case .ask: return "Ask library"
        case .reader: return "Reflow and translation"
        }
    }
}

/// iPad 居中表单 560 × 最高 820（原型 .formsheet）；iPhone 为全高底部表单
struct V3SheetSize: ViewModifier {
    var width: CGFloat
    var height: CGFloat
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.presentationSizing(V3FormSizing(width: width, height: height)).presentationDetents([.large])
        } else {
            content.presentationDetents([.large])
        }
    }
}

@available(iOS 18, *)
struct V3FormSizing: PresentationSizing {
    var width: CGFloat
    var height: CGFloat
    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        ProposedViewSize(width: width, height: height)
    }
}
