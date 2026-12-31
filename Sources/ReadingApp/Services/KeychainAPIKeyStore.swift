import Foundation
import LocalAuthentication
import ReadingCore
import Security

/// Result of a single macOS Keychain secret-data read.
public enum KeychainReadResult: Equatable, Sendable {
    case found(Data)
    case notFound
    case authFailed(status: Int32)
    case error(status: Int32)
}

/// Outcome of a non-interactive silent probe before showing the synchronized Keychain guide.
public enum KeychainSilentProbeOutcome: Equatable, Sendable {
    case loadedSilently([AIProviderKind: String])
    case noKeys
    case requiresInteractiveAuth
    case unavailable(APIKeyStorageError)
}

/// Outcome of a Keychain secret read, including whether the call required interactive user approval.
public struct KeychainReadOutcome: Equatable, Sendable {
    public let result: KeychainReadResult
    public let requiredUserInteraction: Bool

    public init(result: KeychainReadResult, requiredUserInteraction: Bool = false) {
        self.result = result
        self.requiredUserInteraction = requiredUserInteraction
    }
}

/// Thin injectable system boundary around macOS Keychain APIs so unit and flow tests
/// never trigger real system password dialogs.
public protocol KeychainBackend: Sendable {
    /// Non-secret metadata-only existence check (`kSecReturnAttributes: true`, never `kSecReturnData`).
    func itemExists(service: String, account: String) -> Bool
    func readItem(service: String, account: String, allowUserInteraction: Bool) -> KeychainReadOutcome
    func writeItem(service: String, account: String, label: String, data: Data) -> OSStatus
    func deleteItem(service: String, account: String) -> OSStatus
}

/// Production `KeychainBackend` backed by Security.framework and LocalAuthentication.
public struct SystemKeychainBackend: KeychainBackend {
    /// Threshold above which a `SecItemCopyMatching` call is considered to have waited on a user dialog.
    public static let nonInteractiveThresholdSeconds: TimeInterval = 0.35

    internal struct SecurityOps: Sendable {
        let getUserInteractionAllowed: @Sendable () -> Bool
        let setUserInteractionAllowed: @Sendable (Bool) -> Void
        let copyMatching: @Sendable (_ service: String, _ account: String, _ allowUserInteraction: Bool) -> (status: OSStatus, data: Data?)

        static let live = SecurityOps(
            getUserInteractionAllowed: {
                var allowed: DarwinBoolean = true
                _ = SecKeychainGetUserInteractionAllowed(&allowed)
                return allowed.boolValue
            },
            setUserInteractionAllowed: { allowed in
                _ = SecKeychainSetUserInteractionAllowed(allowed)
            },
            copyMatching: { service, account, allowUserInteraction in
                var query: [String: Any] = [
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrService as String: service,
                    kSecAttrAccount as String: account,
                    kSecReturnData as String: true,
                    kSecMatchLimit as String: kSecMatchLimitOne
                ]
                if !allowUserInteraction {
                    // macOS legacy file-based Login Keychain ignores `kSecUseAuthenticationContext` and
                    // `kSecUseAuthenticationUIFail` on `SecItemCopyMatching`; toggling
                    // `SecKeychainSetUserInteractionAllowed(false)` reliably suppresses the OS password
                    // dialog so Phase 0 silent probes return `errSecInteractionNotAllowed` immediately.
                    let context = LAContext()
                    context.interactionNotAllowed = true
                    query[kSecUseAuthenticationContext as String] = context
                    query[kSecUseAuthenticationUI as String] = kSecUseAuthenticationUIFail
                }
                var item: CFTypeRef?
                let status = SecItemCopyMatching(query as CFDictionary, &item)
                return (status, item as? Data)
            }
        )
    }

    internal final class UserInteractionCoordinator: @unchecked Sendable {
        private let condition = NSCondition()
        private var activeInteractiveReads = 0
        private var activeSilentProbes = 0

        func withInteractiveRead<T>(setAllowed: (Bool) -> Void, _ body: () -> T) -> T {
            condition.lock()
            // Register intent before waiting so newly arriving silent probes cannot starve this read.
            activeInteractiveReads += 1
            while activeSilentProbes > 0 {
                condition.wait()
            }
            setAllowed(true)
            condition.unlock()
            defer {
                condition.lock()
                activeInteractiveReads -= 1
                condition.broadcast()
                condition.unlock()
            }
            return body()
        }

        func withSilentProbeIfAllowed<T>(getAllowed: () -> Bool, setAllowed: (Bool) -> Void, _ body: () -> T) -> T? {
            condition.lock()
            while activeSilentProbes > 0 && activeInteractiveReads == 0 {
                condition.wait()
            }
            guard activeInteractiveReads == 0 else {
                condition.unlock()
                return nil
            }
            activeSilentProbes += 1
            let previousAllowed = getAllowed()
            setAllowed(false)
            condition.unlock()
            defer {
                condition.lock()
                setAllowed(activeInteractiveReads > 0 ? true : previousAllowed)
                activeSilentProbes -= 1
                condition.broadcast()
                condition.unlock()
            }
            return body()
        }
    }

    private static let sharedCoordinator = UserInteractionCoordinator()
    private let coordinator: UserInteractionCoordinator
    private let securityOps: SecurityOps

    public init() {
        self.coordinator = Self.sharedCoordinator
        self.securityOps = .live
    }

    internal init(
        coordinator: UserInteractionCoordinator = UserInteractionCoordinator(),
        securityOps: SecurityOps
    ) {
        self.coordinator = coordinator
        self.securityOps = securityOps
    }

    public func itemExists(service: String, account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        return status == errSecSuccess
    }

    public func readItem(service: String, account: String, allowUserInteraction: Bool) -> KeychainReadOutcome {
        let outcome: (status: OSStatus, data: Data?, elapsed: TimeInterval)?
        if !allowUserInteraction {
            outcome = coordinator.withSilentProbeIfAllowed(
                getAllowed: securityOps.getUserInteractionAllowed,
                setAllowed: securityOps.setUserInteractionAllowed
            ) {
                let start = CFAbsoluteTimeGetCurrent()
                let result = securityOps.copyMatching(service, account, false)
                return (result.status, result.data, CFAbsoluteTimeGetCurrent() - start)
            }
        } else {
            outcome = coordinator.withInteractiveRead(
                setAllowed: securityOps.setUserInteractionAllowed
            ) {
                let start = CFAbsoluteTimeGetCurrent()
                let result = securityOps.copyMatching(service, account, true)
                return (result.status, result.data, CFAbsoluteTimeGetCurrent() - start)
            }
        }

        guard let outcome else {
            return KeychainReadOutcome(
                result: .authFailed(status: errSecInteractionNotAllowed),
                requiredUserInteraction: false
            )
        }

        let requiredInteraction = outcome.elapsed >= Self.nonInteractiveThresholdSeconds

        if outcome.status == errSecSuccess {
            guard let data = outcome.data else {
                return KeychainReadOutcome(result: .error(status: errSecDecode), requiredUserInteraction: requiredInteraction)
            }
            return KeychainReadOutcome(result: .found(data), requiredUserInteraction: requiredInteraction)
        }
        if outcome.status == errSecItemNotFound {
            return KeychainReadOutcome(result: .notFound, requiredUserInteraction: false)
        }
        if KeychainAPIKeyStore.isAuthStatus(outcome.status) {
            return KeychainReadOutcome(result: .authFailed(status: outcome.status), requiredUserInteraction: requiredInteraction)
        }
        return KeychainReadOutcome(result: .error(status: outcome.status), requiredUserInteraction: requiredInteraction)
    }

    public func writeItem(service: String, account: String, label: String, data: Data) -> OSStatus {
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrLabel as String: label
        ]
        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return errSecSuccess
        }
        if updateStatus == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrLabel as String] = label
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            return SecItemAdd(addQuery as CFDictionary, nil)
        }
        return updateStatus
    }

    public func deleteItem(service: String, account: String) -> OSStatus {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecItemNotFound ? errSecSuccess : status
    }
}

/// Consolidated single-item macOS Keychain store (ADR-0020).
/// Packs all AI provider keys into one JSON dictionary item so users grant "Always Allow"
/// at most once per app update, while transparently migrating legacy per-provider items.
public final class KeychainAPIKeyStore: APIKeyStoring, @unchecked Sendable {
    public static let defaultServiceName = "com.glossa.apikeys"
    public static let consolidatedAccount = "glossa_all_providers_v1"
    public static let consolidatedLabel = "API Key"

    private let serviceName: String
    private let backend: any KeychainBackend
    private let lock = NSLock()
    private var cachedDictionary: [AIProviderKind: String]? = nil

    public init(
        serviceName: String = KeychainAPIKeyStore.defaultServiceName,
        backend: any KeychainBackend = SystemKeychainBackend()
    ) {
        self.serviceName = serviceName
        self.backend = backend
    }

    public var hasLoadedMemoryCache: Bool {
        lock.withLock { cachedDictionary != nil }
    }

    public func hasConsolidatedItemMetadata() -> Bool {
        backend.itemExists(service: serviceName, account: Self.consolidatedAccount)
    }

    public func hasLegacyItemMetadata() -> Bool {
        AIProviderKind.allCases.contains {
            backend.itemExists(service: serviceName, account: $0.rawValue)
        }
    }

    public func hasAnyItemMetadata() -> Bool {
        hasConsolidatedItemMetadata() || hasLegacyItemMetadata()
    }

    public func invalidateCache() {
        lock.withLock { cachedDictionary = nil }
    }

    /// Performs a non-interactive silent load of Keychain credentials so the app can either
    /// proceed silently when macOS already permanently allows this binary, or show the
    /// synchronized guide before triggering an OS password prompt (including same-version re-signs).
    public func probeSilentLoad() -> KeychainSilentProbeOutcome {
        guard hasAnyItemMetadata() else { return .noKeys }
        do {
            let loaded = try loadAllKeysUncached(allowUserInteraction: false)
            if loaded.requiredUserInteraction {
                invalidateCache()
                return .requiresInteractiveAuth
            }
            if loaded.keys.isEmpty && !hasConsolidatedItemMetadata() {
                return .noKeys
            }
            return .loadedSilently(loaded.keys)
        } catch let error as APIKeyStorageError {
            invalidateCache()
            switch error {
            case .keychainAccessDenied, .keychainAuthNotPermanent:
                return .requiresInteractiveAuth
            case .keychainUnavailable, .localFileDecryptionFailed, .localFileIOFailed:
                return .unavailable(error)
            }
        } catch {
            invalidateCache()
            return .requiresInteractiveAuth
        }
    }

    /// Non-mutating check reporting whether macOS currently requires interactive authorization
    /// to read stored Keychain credentials (consolidated or legacy per-provider items).
    public func probeRequiresInteractiveAuthorization() -> Bool {
        if hasConsolidatedItemMetadata() {
            let outcome = backend.readItem(
                service: serviceName,
                account: Self.consolidatedAccount,
                allowUserInteraction: false
            )
            switch outcome.result {
            case .found:
                return outcome.requiredUserInteraction
            case .authFailed:
                return true
            case .notFound, .error:
                return false
            }
        }

        let legacyProviders = AIProviderKind.allCases.filter {
            backend.itemExists(service: serviceName, account: $0.rawValue)
        }
        for provider in legacyProviders {
            let outcome = backend.readItem(
                service: serviceName,
                account: provider.rawValue,
                allowUserInteraction: false
            )
            switch outcome.result {
            case .found:
                if outcome.requiredUserInteraction { return true }
            case .authFailed:
                return true
            case .notFound, .error:
                continue
            }
        }
        return false
    }

    /// Reads the consolidated item directly from the backend, bypassing in-memory cache
    /// (used by Two-Check permanent-authorization verification).
    public func readConsolidatedItemDirectly(allowUserInteraction: Bool) -> KeychainReadOutcome {
        backend.readItem(
            service: serviceName,
            account: Self.consolidatedAccount,
            allowUserInteraction: allowUserInteraction
        )
    }

    public func apiKey(for provider: AIProviderKind) throws -> String? {
        if let cached = lock.withLock({ cachedDictionary }) {
            return cached[provider]
        }
        let loaded = try loadAllKeysUncached(allowUserInteraction: true)
        return loaded.keys[provider]
    }

    public func setAPIKey(_ key: String?, for provider: AIProviderKind) throws {
        var existing: [AIProviderKind: String]
        if let cached = lock.withLock({ cachedDictionary }) {
            existing = cached
        } else if hasAnyItemMetadata() {
            existing = try loadAllKeysUncached(allowUserInteraction: true).keys
        } else {
            existing = [:]
        }

        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            existing.removeValue(forKey: provider)
        } else {
            existing[provider] = trimmed
        }
        try saveAllKeys(existing)
    }

    /// Loads all provider keys directly from the Keychain backend, migrating legacy
    /// per-provider items into the single consolidated item when needed.
    public func loadAllKeysUncached(
        allowUserInteraction: Bool = true
    ) throws -> (keys: [AIProviderKind: String], requiredUserInteraction: Bool) {
        let outcome = backend.readItem(
            service: serviceName,
            account: Self.consolidatedAccount,
            allowUserInteraction: allowUserInteraction
        )

        switch outcome.result {
        case .found(let data):
            let dict = try decodeDictionary(from: data)
            lock.withLock { cachedDictionary = dict }
            return (dict, outcome.requiredUserInteraction)

        case .authFailed(let status):
            throw APIKeyStorageError.keychainAccessDenied(status: status)

        case .error(let status):
            throw APIKeyStorageError.keychainUnavailable(status: status, detail: "讀取合併項目失敗")

        case .notFound:
            return try migrateLegacyItemsIfPresent(allowUserInteraction: allowUserInteraction)
        }
    }

    /// Writes all non-empty provider keys into the single consolidated Keychain item,
    /// cleaning up any legacy per-provider items after the consolidated write succeeds.
    public func saveAllKeys(_ keys: [AIProviderKind: String]) throws {
        let cleaned = Self.sanitize(keys)
        if cleaned.isEmpty {
            try deleteAllKeys()
            lock.withLock { cachedDictionary = [:] }
            return
        }

        let data = try encodeDictionary(cleaned)
        let status = backend.writeItem(
            service: serviceName,
            account: Self.consolidatedAccount,
            label: Self.consolidatedLabel,
            data: data
        )
        guard status == errSecSuccess else {
            if Self.isAuthStatus(status) {
                throw APIKeyStorageError.keychainAccessDenied(status: status)
            }
            throw APIKeyStorageError.keychainUnavailable(status: status, detail: "寫入合併項目失敗")
        }

        for provider in AIProviderKind.allCases {
            let deleteStatus = backend.deleteItem(service: serviceName, account: provider.rawValue)
            if deleteStatus != errSecSuccess && deleteStatus != errSecItemNotFound {
                throw APIKeyStorageError.keychainUnavailable(status: deleteStatus, detail: "清除舊版鑰匙圈項目失敗")
            }
        }
        lock.withLock { cachedDictionary = cleaned }
    }

    /// Removes both the consolidated item and any legacy per-provider items.
    public func deleteAllKeys() throws {
        var firstError: OSStatus? = nil
        let consolidatedStatus = backend.deleteItem(service: serviceName, account: Self.consolidatedAccount)
        if consolidatedStatus != errSecSuccess && consolidatedStatus != errSecItemNotFound {
            firstError = consolidatedStatus
        }
        for provider in AIProviderKind.allCases {
            let status = backend.deleteItem(service: serviceName, account: provider.rawValue)
            if status != errSecSuccess && status != errSecItemNotFound && firstError == nil {
                firstError = status
            }
        }
        lock.withLock { cachedDictionary = nil }
        if let err = firstError {
            if Self.isAuthStatus(err) {
                throw APIKeyStorageError.keychainAccessDenied(status: err)
            }
            throw APIKeyStorageError.keychainUnavailable(status: err, detail: "刪除舊鑰匙圈紀錄失敗")
        }
    }

    // MARK: - Private Helpers

    private func migrateLegacyItemsIfPresent(
        allowUserInteraction: Bool
    ) throws -> (keys: [AIProviderKind: String], requiredUserInteraction: Bool) {
        let legacyProviders = AIProviderKind.allCases.filter {
            backend.itemExists(service: serviceName, account: $0.rawValue)
        }
        guard !legacyProviders.isEmpty else {
            lock.withLock { cachedDictionary = [:] }
            return ([:], false)
        }

        var migrated: [AIProviderKind: String] = [:]
        var anyRequiredInteraction = false

        for provider in legacyProviders {
            let outcome = backend.readItem(
                service: serviceName,
                account: provider.rawValue,
                allowUserInteraction: allowUserInteraction
            )
            if outcome.requiredUserInteraction {
                anyRequiredInteraction = true
            }
            switch outcome.result {
            case .found(let data):
                guard let key = String(data: data, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) else {
                    continue
                }
                if !key.isEmpty {
                    migrated[provider] = key
                }
            case .notFound:
                continue
            case .authFailed(let status):
                throw APIKeyStorageError.keychainAccessDenied(status: status)
            case .error(let status):
                throw APIKeyStorageError.keychainUnavailable(status: status, detail: "讀取舊版鑰匙圈項目失敗")
            }
        }

        guard !migrated.isEmpty else {
            lock.withLock { cachedDictionary = [:] }
            return ([:], anyRequiredInteraction)
        }

        let data = try encodeDictionary(migrated)
        let writeStatus = backend.writeItem(
            service: serviceName,
            account: Self.consolidatedAccount,
            label: Self.consolidatedLabel,
            data: data
        )
        guard writeStatus == errSecSuccess else {
            if Self.isAuthStatus(writeStatus) {
                throw APIKeyStorageError.keychainAccessDenied(status: writeStatus)
            }
            throw APIKeyStorageError.keychainUnavailable(status: writeStatus, detail: "整併寫入合併項目失敗")
        }

        // Only remove legacy per-provider items after consolidated write succeeds.
        for provider in legacyProviders {
            let deleteStatus = backend.deleteItem(service: serviceName, account: provider.rawValue)
            if deleteStatus != errSecSuccess && deleteStatus != errSecItemNotFound {
                throw APIKeyStorageError.keychainUnavailable(status: deleteStatus, detail: "清除舊版鑰匙圈項目失敗")
            }
        }
        lock.withLock { cachedDictionary = migrated }
        return (migrated, anyRequiredInteraction)
    }

    private func encodeDictionary(_ dict: [AIProviderKind: String]) throws -> Data {
        let raw = Dictionary(uniqueKeysWithValues: dict.map { ($0.key.rawValue, $0.value) })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(raw)
    }

    private func decodeDictionary(from data: Data) throws -> [AIProviderKind: String] {
        guard let raw = try? JSONDecoder().decode([String: String].self, from: data) else {
            throw APIKeyStorageError.keychainUnavailable(status: errSecDecode, detail: "無法解碼鑰匙圈合併資料")
        }
        var result: [AIProviderKind: String] = [:]
        for (key, value) in raw {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if let provider = AIProviderKind(rawValue: key), !trimmed.isEmpty {
                result[provider] = trimmed
            }
        }
        return result
    }

    private static func sanitize(_ keys: [AIProviderKind: String]) -> [AIProviderKind: String] {
        var result: [AIProviderKind: String] = [:]
        for (provider, value) in keys {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                result[provider] = trimmed
            }
        }
        return result
    }

    fileprivate static func isAuthStatus(_ status: OSStatus) -> Bool {
        status == errSecAuthFailed || status == errSecUserCanceled || status == errSecInteractionNotAllowed
    }
}
