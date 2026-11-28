import Foundation

/// OpenAI 兼容模型目录接口中的单个模型。
struct ModelInfo: Decodable, Sendable {
    let id: String
    let ownedBy: String?

    enum CodingKeys: String, CodingKey {
        case id
        case ownedBy = "owned_by"
    }
}

/// 设置页可直接使用的模型选项。
struct AIModelOption: Identifiable, Equatable, Sendable {
    let id: String
    let ownedBy: String?
}

private struct ModelsResponse: Decodable {
    let data: [ModelInfo]
}

private enum ModelCatalogError: LocalizedError {
    case missingToken(provider: AIProvider)
    case invalidEndpoint(provider: AIProvider)
    case http(provider: AIProvider, statusCode: Int)
    case unsupported(provider: AIProvider, statusCode: Int)
    case network(provider: AIProvider)
    case invalidResponse(provider: AIProvider, statusCode: Int?)
    case emptyCatalog(provider: AIProvider)

    var errorDescription: String? {
        switch self {
        case .missingToken(let provider):
            return "\(provider.displayName) 模型目录获取失败：API Key 不能为空（HTTP 请求未发送）。"
        case .invalidEndpoint(let provider):
            return "\(provider.displayName) 模型目录获取失败：接口地址无效（HTTP 请求未发送）。"
        case .http(let provider, let statusCode):
            return "\(provider.displayName) 模型目录获取失败：HTTP 状态码 \(statusCode)。请检查 API Key 和接口权限后重试。"
        case .unsupported(let provider, let statusCode):
            return "\(provider.displayName) 不支持模型目录接口（HTTP 状态码 \(statusCode)），无法获取最新模型。"
        case .network(let provider):
            return "\(provider.displayName) 模型目录获取失败：网络连接异常（HTTP 状态不可用）。请检查网络后重试。"
        case .invalidResponse(let provider, let statusCode):
            let status = statusCode.map { "HTTP 状态码 \($0)" } ?? "HTTP 状态未知"
            return "\(provider.displayName) 模型目录响应无效（\(status)）：无法解析 data 模型数组。"
        case .emptyCatalog(let provider):
            return "\(provider.displayName) 模型目录为空（HTTP 请求成功），未找到可用模型。"
        }
    }
}

extension AIService {
    /// 从服务商实时获取模型目录；不支持的接口会直接报错，不回退到静态模型列表。
    static func fetchModels(provider: AIProvider, token: String) async throws -> [AIModelOption] {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            throw ModelCatalogError.missingToken(provider: provider)
        }

#if DEBUG
        if ProcessInfo.processInfo.environment["FLIB_UI_TEST"] == "1" {
            throw ModelCatalogError.network(provider: provider)
        }
#endif

        guard let url = URL(string: provider.apiBaseURL + "/models") else {
            throw ModelCatalogError.invalidEndpoint(provider: provider)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 30

        let data: Data
        let response: URLResponse
        do {
            try Task.checkCancellation()
            (data, response) = try await URLSession.shared.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            // 不拼接底层错误，避免错误描述意外包含请求凭据。
            throw ModelCatalogError.network(provider: provider)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw ModelCatalogError.invalidResponse(provider: provider, statusCode: nil)
        }
        let statusCode = httpResponse.statusCode
        guard (200..<300).contains(statusCode) else {
            if [404, 405, 501].contains(statusCode) {
                throw ModelCatalogError.unsupported(provider: provider, statusCode: statusCode)
            }
            throw ModelCatalogError.http(provider: provider, statusCode: statusCode)
        }

        let payload: ModelsResponse
        do {
            payload = try JSONDecoder().decode(ModelsResponse.self, from: data)
        } catch {
            throw ModelCatalogError.invalidResponse(provider: provider, statusCode: statusCode)
        }

        var modelsByID: [String: AIModelOption] = [:]
        for model in payload.data {
            let id = model.id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty else { continue }

            let option = AIModelOption(id: id, ownedBy: model.ownedBy)
            if let existing = modelsByID[id], existing.ownedBy != nil || option.ownedBy == nil {
                continue
            }
            modelsByID[id] = option
        }

        let models = modelsByID.values.sorted { $0.id < $1.id }
        guard !models.isEmpty else {
            throw ModelCatalogError.emptyCatalog(provider: provider)
        }
        return models
    }
}
