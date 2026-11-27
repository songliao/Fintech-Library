import Foundation
import Security

enum Keychain {
    private static let service = "com.liaosong.fintechlibrary.deepseek"
    private static let account = "api-token"

    /// 最近一次写入失败的原因（nil = 成功）
    static var lastWriteError: String?

    /// 保存 token；keychain 失败时降级 UserDefaults（明确标记），返回错误描述（nil = 成功）
    @discardableResult
    static func setToken(_ token: String) -> String? {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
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
                lastWriteError = "钥匙串写入失败（错误码 \(status)），已降级保存到本机偏好设置"
            }
        }
        // 双写 UserDefaults 兜底（token 本就只存用户自己设备上）
        UserDefaults.standard.set(keychainOK ? nil : token, forKey: "deepseekTokenFallback")
        if token.isEmpty { lastWriteError = nil }
        return keychainOK ? nil : lastWriteError
    }

    static func getToken() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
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
        // 钥匙串缺失时读兜底
        return UserDefaults.standard.string(forKey: "deepseekTokenFallback")
    }
}