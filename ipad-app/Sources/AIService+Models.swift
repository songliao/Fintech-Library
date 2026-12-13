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
            return String(localized: "Couldn't fetch \(provider.displayName) models: the API key is empty (no request was sent).")
        case .invalidEndpoint(let provider):
            return String(localized: "Couldn't fetch \(provider.displayName) models: the API address is invalid (no request was sent).")
        case .http(let provider, let statusCode):
            return String(localized: "Couldn't fetch \(provider.displayName) models: HTTP \(statusCode). Check the API key and its permissions, then try again.")
        case .unsupported(let provider, let statusCode):
            return String(localized: "\(provider.displayName) has no model list API (HTTP \(statusCode)), so the latest models can't be fetched.")
        case .network(let provider):
            return String(localized: "Couldn't fetch \(provider.displayName) models: network error (no HTTP status). Check your connection and try again.")
        case .invalidResponse(let provider, let statusCode):
            let status = statusCode.map { String(localized: "HTTP status \($0)") } ?? String(localized: "unknown HTTP status")
            return String(localized: "\(provider.displayName) returned an invalid model list (\(status)): the data array could not be parsed.")
        case .emptyCatalog(let provider):
            return String(localized: "\(provider.displayName) returned an empty model list (the request succeeded). No models available.")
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
