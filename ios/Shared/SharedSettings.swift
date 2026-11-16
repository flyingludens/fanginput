/// App 与键盘扩展共享的设置。
///
/// 不用 App Group（免费签名的组受限），走 keychain：两端 profile 都带
/// keychain-access-groups = TEAMID.* 通配，同一 access group 两边都能读写。
/// 写入端是容器 App 的设置页，读取端是键盘扩展（viewWillAppear 刷新）。
import Foundation
import Security

struct KeyboardSettings: Codable, Equatable {
    var t9Enabled = false
    var fuzzyEnabled = true
    var hapticsEnabled = true
}

enum SharedSettings {
    /// 与两个 target 的 entitlements（keychain-access-groups）保持一致
    static let accessGroup = "24755ZUD99.com.yg.inputmethod.bestinput"
    private static let service = "com.yg.inputmethod.bestinput.settings"
    private static let account = "keyboard"

    static func load() -> KeyboardSettings {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessGroup as String: accessGroup,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let settings = try? JSONDecoder().decode(KeyboardSettings.self, from: data) else {
            return KeyboardSettings()
        }
        return settings
    }

    static func save(_ settings: KeyboardSettings) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessGroup as String: accessGroup,
        ]
        SecItemDelete(base as CFDictionary)   // 幂等：先删再插
        var add = base
        add[kSecValueData as String] = (try? JSONEncoder().encode(settings)) ?? Data()
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
}
