import Foundation
import Security
import ReadingCore

/// Production `APIKeyStoring` backed by macOS Keychain (never written into SQLite or backup files).
public final class KeychainAPIKeyStore: APIKeyStoring, @unchecked Sendable {
    private let serviceName: String
    private let lock = NSLock()

    public static let defaultServiceName = "com.glossa.apikeys"

    public init(serviceName: String = KeychainAPIKeyStore.defaultServiceName) {
        self.serviceName = serviceName
    }

    public func apiKey(for provider: AIProviderKind) throws -> String? {
        try lock.withLock {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: serviceName,
                kSecAttrAccount as String: provider.rawValue,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne
            ]
            var item: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &item)
            if status == errSecItemNotFound {
                return nil
            }
            guard status == errSecSuccess else {
                throw ReadingCoreError.ioError("無法從 Keychain 讀取金鑰（狀態碼 \(status)）。")
            }
            guard let data = item as? Data, let key = String(data: data, encoding: .utf8) else {
                throw ReadingCoreError.ioError("無法解碼 Keychain 金鑰資料。")
            }
            return key
        }
    }

    public func setAPIKey(_ key: String?, for provider: AIProviderKind) throws {
        try lock.withLock {
            let baseQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: serviceName,
                kSecAttrAccount as String: provider.rawValue
            ]

            let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if trimmed.isEmpty {
                let status = SecItemDelete(baseQuery as CFDictionary)
                if status != errSecSuccess && status != errSecItemNotFound {
                    throw ReadingCoreError.ioError("無法從 Keychain 移除金鑰（狀態碼 \(status)）。")
                }
                return
            }

            let data = Data(trimmed.utf8)
            let updateStatus = SecItemUpdate(
                baseQuery as CFDictionary,
                [kSecValueData as String: data] as CFDictionary
            )
            if updateStatus == errSecSuccess {
                return
            }
            if updateStatus == errSecItemNotFound {
                var addQuery = baseQuery
                addQuery[kSecValueData as String] = data
                addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
                let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
                if addStatus != errSecSuccess {
                    throw ReadingCoreError.ioError("無法儲存金鑰至 Keychain（狀態碼 \(addStatus)）。")
                }
                return
            }
            throw ReadingCoreError.ioError("無法更新 Keychain 金鑰（狀態碼 \(updateStatus)）。")
        }
    }
}
