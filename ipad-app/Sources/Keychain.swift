import Foundation
import Security

enum Keychain {
    private static let service = "com.liaosong.fintechlibrary.deepseek"

    /// 各服务商独立的钥匙串账户名（deepseek 沿用旧账户，老用户的 token 无需迁移）
    static func account(for provider: String) -> String {
        provider == AIProvider.zhipu.rawValue ? "api-token-zhipu" : "api-token"
    }

    /// 最近一次写入失败的原因（nil = 成功）
    static var lastWriteError: String?

    static func token(for provider: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account(for: provider),
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
           let data = out as? Data,
           let token = String(data: data, encoding: .utf8),
           !token.isEmpty {
            return token
        }
        // 钥匙串缺失时读 UserDefaults 兜底（写入失败时的降级路径）
        return UserDefaults.standard.string(forKey: "aiTokenFallback.\(provider)")
    }

    /// 保存 token；keychain 失败时降级 UserDefaults（明确标记），返回错误描述（nil = 成功）
    @discardableResult
    static func setToken(_ token: String, for provider: String) -> String? {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account(for: provider),
        ]
        SecItemDelete(base as CFDictionary)
        var keychainOK = true
        if !token.isEmpty {
            var attrs = base
            attrs[kSecValueData as String] = Data(token.utf8)
            attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let status = SecItemAdd(attrs as CFDictionary, nil)
            if status != errSecSuccess {
                keychainOK = false
                lastWriteError = String(localized: "Couldn't write to the keychain (error \(status)). Saved in this device's preferences instead.")
            }
        }
        UserDefaults.standard.set(keychainOK ? nil : token, forKey: "aiTokenFallback.\(provider)")
        if token.isEmpty { lastWriteError = nil }
        return keychainOK ? nil : lastWriteError
    }
}
