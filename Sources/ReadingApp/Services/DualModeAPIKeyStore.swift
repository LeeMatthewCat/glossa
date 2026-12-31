import Foundation
import ReadingCore

/// Device-local preference store for API key storage mode and authorized Keychain app version.
/// Stored strictly outside `user.sqlite` so database backup/restore never overwrites device settings.
public protocol APIKeyStoragePreferencesStoring: AnyObject, Sendable {
    var storageMode: APIKeyStorageMode { get set }
    var authorizedKeychainAppVersion: String? { get set }
}

/// Thread-safe `UserDefaults`-backed device preference store (production).
public final class UserDefaultsAPIKeyStoragePreferencesStore: APIKeyStoragePreferencesStoring, @unchecked Sendable {
    public static let storageModeKey = "glossa.security.apiKeyStorageMode"
    public static let authorizedKeychainVersionKey = "glossa.security.authorizedKeychainAppVersion"

    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var storageMode: APIKeyStorageMode {
        get {
            lock.withLock {
                guard let raw = defaults.string(forKey: Self.storageModeKey),
                      let mode = APIKeyStorageMode(rawValue: raw) else {
                    return .keychain
                }
                return mode
            }
        }
        set {
            lock.withLock {
                defaults.set(newValue.rawValue, forKey: Self.storageModeKey)
            }
        }
    }

    public var authorizedKeychainAppVersion: String? {
        get {
            lock.withLock {
                defaults.string(forKey: Self.authorizedKeychainVersionKey)
            }
        }
        set {
            lock.withLock {
                if let newValue, !newValue.isEmpty {
                    defaults.set(newValue, forKey: Self.authorizedKeychainVersionKey)
                } else {
                    defaults.removeObject(forKey: Self.authorizedKeychainVersionKey)
                }
            }
        }
    }
}

/// Thread-safe in-memory device preference store for tests and isolated sandboxes.
public final class InMemoryAPIKeyStoragePreferencesStore: APIKeyStoragePreferencesStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var _storageMode: APIKeyStorageMode
    private var _authorizedKeychainAppVersion: String?

    public init(
        storageMode: APIKeyStorageMode = .keychain,
        authorizedKeychainAppVersion: String? = nil
    ) {
        self._storageMode = storageMode
        self._authorizedKeychainAppVersion = authorizedKeychainAppVersion
    }

    public var storageMode: APIKeyStorageMode {
        get { lock.withLock { _storageMode } }
        set { lock.withLock { _storageMode = newValue } }
    }

    public var authorizedKeychainAppVersion: String? {
        get { lock.withLock { _authorizedKeychainAppVersion } }
        set { lock.withLock { _authorizedKeychainAppVersion = newValue } }
    }
}

/// Dual-mode `APIKeyStoring` coordinator routing reads and writes strictly to either
/// macOS Keychain (single consolidated item) or the local encrypted file (ADR-0020).
public final class DualModeAPIKeyStore: APIKeyStoring, @unchecked Sendable {
    public let keychainStore: KeychainAPIKeyStore
    public let localFileStore: LocalEncryptedAPIKeyStore
    public let preferencesStore: any APIKeyStoragePreferencesStoring
    public let currentAppVersion: String

    private let lock = NSLock()
    private var _onLocalFileDecryptionFailed: (@Sendable () -> Void)? = nil

    public init(
        keychainStore: KeychainAPIKeyStore,
        localFileStore: LocalEncryptedAPIKeyStore,
        preferencesStore: any APIKeyStoragePreferencesStoring,
        currentAppVersion: String
    ) {
        self.keychainStore = keychainStore
        self.localFileStore = localFileStore
        self.preferencesStore = preferencesStore
        self.currentAppVersion = currentAppVersion
    }

    public var currentMode: APIKeyStorageMode {
        preferencesStore.storageMode
    }

    public var isCurrentVersionKeychainAuthorized: Bool {
        preferencesStore.authorizedKeychainAppVersion == currentAppVersion
    }

    public func setOnLocalFileDecryptionFailed(_ handler: (@Sendable () -> Void)?) {
        lock.withLock { _onLocalFileDecryptionFailed = handler }
    }

    public var requiresDeferredInteractiveUnlock: Bool {
        currentMode == .keychain
            && !keychainStore.hasLoadedMemoryCache
            && keychainStore.hasAnyItemMetadata()
    }

    public func apiKey(for provider: AIProviderKind) throws -> String? {
        switch currentMode {
        case .keychain:
            return try keychainStore.apiKey(for: provider)
        case .localEncryptedFile:
            do {
                return try localFileStore.apiKey(for: provider)
            } catch let error as APIKeyStorageError {
                if case .localFileDecryptionFailed = error {
                    let callback = lock.withLock { _onLocalFileDecryptionFailed }
                    callback?()
                }
                throw error
            }
        }
    }

    public func setAPIKey(_ key: String?, for provider: AIProviderKind) throws {
        switch currentMode {
        case .keychain:
            try keychainStore.setAPIKey(key, for: provider)
            if keychainStore.hasAnyItemMetadata() {
                preferencesStore.authorizedKeychainAppVersion = currentAppVersion
            } else {
                preferencesStore.authorizedKeychainAppVersion = nil
            }
        case .localEncryptedFile:
            try localFileStore.setAPIKey(key, for: provider)
        }
    }

    public func invalidateCaches() {
        keychainStore.invalidateCache()
    }

    /// Sets the initial API key storage mode chosen during first-launch onboarding
    /// without reading, migrating, or prompting macOS Keychain.
    public func setModeDirectlyForInitialOnboarding(_ mode: APIKeyStorageMode) {
        preferencesStore.storageMode = mode
        if mode == .localEncryptedFile {
            preferencesStore.authorizedKeychainAppVersion = nil
        }
        invalidateCaches()
    }

    /// Creates a fully isolated in-memory/temp store for unit tests and previews so defaults never touch real Keychain or disk.
    public static func makeIsolatedFallback() -> DualModeAPIKeyStore {
        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("glossa-isolated-keys-\(UUID().uuidString).enc")
        return DualModeAPIKeyStore(
            keychainStore: KeychainAPIKeyStore(
                serviceName: "local.glossa.test-isolated",
                backend: IsolatedEmptyKeychainBackend()
            ),
            localFileStore: LocalEncryptedAPIKeyStore(
                fileURL: tempFile,
                deviceIdentity: StaticDeviceIdentity(uuid: "isolated-uuid", username: "isolated-user")
            ),
            preferencesStore: InMemoryAPIKeyStoragePreferencesStore(),
            currentAppVersion: "0.0.0"
        )
    }

    private struct StaticDeviceIdentity: DeviceIdentityProviding {
        let uuid: String
        let username: String
        func hardwareUUID() -> String { uuid }
        func accountUsername() -> String { username }
    }

    private struct IsolatedEmptyKeychainBackend: KeychainBackend {
        func itemExists(service: String, account: String) -> Bool { false }
        func readItem(service: String, account: String, allowUserInteraction: Bool) -> KeychainReadOutcome {
            KeychainReadOutcome(result: .notFound, requiredUserInteraction: false)
        }
        func writeItem(service: String, account: String, label: String, data: Data) -> OSStatus { errSecSuccess }
        func deleteItem(service: String, account: String) -> OSStatus { errSecSuccess }
    }
}
