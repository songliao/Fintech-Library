import Foundation

/// AI 模型服务商（用户在设置中选择，填对应 API Key 即可）
enum AIProvider: String, CaseIterable, Identifiable {
    case deepseek
    case zhipu

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .deepseek: return "DeepSeek"
        case .zhipu: return String(localized: "Zhipu GLM")
        }
    }

    /// 设置页与 AI 菜单用的品牌图标（Assets 内 imageset）
    var iconAsset: String {
        switch self {
        case .deepseek: return "ProviderDeepSeek"
        case .zhipu: return "ProviderZhipu"
        }
    }

    /// OpenAI 兼容的 chat/completions 根地址
    var apiBaseURL: String {
        switch self {
        case .deepseek: return "https://api.deepseek.com"
        case .zhipu: return "https://open.bigmodel.cn/api/paas/v4"
        }
    }

    /// 仅用于模型目录不可用时的保守回退，不作为“最新模型”展示。
    var fallbackModels: [String] {
        switch self {
        case .deepseek: return ["deepseek-chat", "deepseek-reasoner"]
        case .zhipu: return ["glm-4-flash"]
        }
    }

    var defaultModel: String {
        fallbackModels[0]
    }

    /// 当前选中的服务商（持久化）
    static var current: AIProvider {
        AIProvider(rawValue: UserDefaults.standard.string(forKey: "aiProvider") ?? "") ?? .deepseek
    }
}
