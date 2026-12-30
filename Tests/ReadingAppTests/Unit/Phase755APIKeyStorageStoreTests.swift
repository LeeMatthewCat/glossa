import Foundation
import ReadingCore
import Security
import XCTest
@testable import ReadingApp
import ReadingTestSupport

/// Phase 7-5.5 (#198): Consolidated Keychain item, local encrypted file,
/// dual-mode coordinator, and device-change graceful degradation tests.
@MainActor
final class Phase755APIKeyStorageStoreTests: XCTestCase {

    // MARK: - Injectable Test Doubles

    private final class FakeKeychainBackend: KeychainBackend, @unchecked Sendable {
        private let lock = NSLock()
        private var items: [String: Data] = [:]
        private var labels: [String: String] = [:]
        var readCallCount = 0
        var writeCallCount = 0
        var deleteCallCount = 0
        var nextReadStatus: OSStatus? = nil
        var nextWriteStatus: OSStatus? = nil
        var nextDeleteStatus: OSStatus? = nil
        var readRequiresInteraction = false
        var failWriteOnConsolidated = false
        private(set) var readAccounts: [String] = []
        private(set) var deletedAccounts: [String] = []

        private func key(service: String, account: String) -> String { "\(service)::\(account)" }

        func seed(service: String = KeychainAPIKeyStore.defaultServiceName, account: String, data: Data) {
            lock.withLock { items[key(service: service, account: account)] = data }
        }

        func storedData(service: String = KeychainAPIKeyStore.defaultServiceName, account: String) -> Data? {
            lock.withLock { items[key(service: service, account: account)] }
        }

        func storedLabel(service: String = KeychainAPIKeyStore.defaultServiceName, account: String) -> String? {
            lock.withLock { labels[key(service: service, account: account)] }
        }

        func allStoredAccounts(service: String = KeychainAPIKeyStore.defaultServiceName) -> Set<String> {
            lock.withLock {
                let prefix = "\(service)::"
                return Set(items.keys.compactMap { $0.hasPrefix(prefix) ? String($0.dropFirst(prefix.count)) : nil })
            }
        }

        func itemExists(service: String, account: String) -> Bool {
            lock.withLock { items[key(service: service, account: account)] != nil }
        }

        func readItem(service: String, account: String, allowUserInteraction: Bool) -> KeychainReadOutcome {
            lock.withLock {
                readCallCount += 1
                readAccounts.append(account)
                if let status = nextReadStatus {
                    return KeychainReadOutcome(result: .authFailed(status: status), requiredUserInteraction: readRequiresInteraction)
                }
                guard let data = items[key(service: service, account: account)] else {
                    return KeychainReadOutcome(result: .notFound, requiredUserInteraction: false)
                }
                return KeychainReadOutcome(result: .found(data), requiredUserInteraction: readRequiresInteraction)
            }
        }

        func writeItem(service: String, account: String, label: String, data: Data) -> OSStatus {
            lock.withLock {
                writeCallCount += 1
                if failWriteOnConsolidated && account == KeychainAPIKeyStore.consolidatedAccount {
                    return errSecAuthFailed
                }
                if let status = nextWriteStatus {
                    return status
                }
                let k = key(service: service, account: account)
                items[k] = data
                labels[k] = label
                return errSecSuccess
            }
        }

        func deleteItem(service: String, account: String) -> OSStatus {
            lock.withLock {
                deleteCallCount += 1
                deletedAccounts.append(account)
                if let status = nextDeleteStatus {
                    return status
                }
                items.removeValue(forKey: key(service: service, account: account))
                labels.removeValue(forKey: key(service: service, account: account))
                return errSecSuccess
            }
        }
    }

    private final class MutableDeviceIdentity: DeviceIdentityProviding, @unchecked Sendable {
        private let lock = NSLock()
        private var _uuid: String
        private var _username: String

        init(uuid: String, username: String) {
            self._uuid = uuid
            self._username = username
        }

        func update(uuid: String? = nil, username: String? = nil) {
            lock.withLock {
                if let uuid { _uuid = uuid }
                if let username { _username = username }
            }
        }

        func hardwareUUID() -> String { lock.withLock { _uuid } }
        func accountUsername() -> String { lock.withLock { _username } }
    }

    private struct FailingTransport: AIHTTPTransport {
        func send(_ request: URLRequest) async throws -> AIHTTPResponse {
            XCTFail("Network must not be called when encrypted key file cannot decrypt")
            return AIHTTPResponse(statusCode: 500, data: Data())
        }
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("phase755-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: - Default Mode & SQLite Isolation

    func testDefaultModeIsKeychainAndPreferencesNeverLiveInSQLite() throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("user.sqlite")
        let service = try ReadingService(userDBPath: dbURL.path)
        let backend = FakeKeychainBackend()
        let keyStore = DualModeAPIKeyStore(
            keychainStore: KeychainAPIKeyStore(backend: backend),
            localFileStore: LocalEncryptedAPIKeyStore(
                fileURL: tempDir.appendingPathComponent("api-keys.enc"),
                deviceIdentity: MutableDeviceIdentity(uuid: "mac-uuid-1", username: "alice")
            ),
            preferencesStore: InMemoryAPIKeyStoragePreferencesStore(),
            currentAppVersion: "1.2.0"
        )
        let appState = AppState(service: service, apiKeyStorageStore: keyStore)

        XCTAssertEqual(appState.apiKeyStorageMode, .keychain)
        XCTAssertEqual(keyStore.currentMode, .keychain)

        // Write a key and authorize version; verify neither mode nor key nor version exists anywhere in SQLite.
        try service.setAPIKey("AIza-secret-test-value", for: .google)
        keyStore.preferencesStore.authorizedKeychainAppVersion = "1.2.0"

        let dbRaw = try Data(contentsOf: dbURL)
        let dbString = String(decoding: dbRaw, as: UTF8.self)
        XCTAssertFalse(dbString.contains("AIza-secret-test-value"))
        XCTAssertFalse(dbString.contains("authorizedKeychainAppVersion"))
        XCTAssertFalse(dbString.contains("apiKeyStorageMode"))
        XCTAssertFalse(dbString.contains("localEncryptedFile"))
    }

    // MARK: - Consolidated Keychain Item & Legacy Migration

    func testKeychainConsolidatesMultipleProvidersIntoSingleItemAndReadsOnce() throws {
        let backend = FakeKeychainBackend()
        let store = KeychainAPIKeyStore(backend: backend)

        try store.setAPIKey("AIza-google-key", for: .google)
        try store.setAPIKey("sk-openai-key", for: .openai)
        try store.setAPIKey("sk-ant-key", for: .anthropic)

        XCTAssertEqual(backend.allStoredAccounts(), [KeychainAPIKeyStore.consolidatedAccount])
        XCTAssertEqual(backend.storedLabel(account: KeychainAPIKeyStore.consolidatedAccount), KeychainAPIKeyStore.consolidatedLabel)

        store.invalidateCache()
        backend.readCallCount = 0

        XCTAssertEqual(try store.apiKey(for: .google), "AIza-google-key")
        XCTAssertEqual(try store.apiKey(for: .openai), "sk-openai-key")
        XCTAssertEqual(try store.apiKey(for: .anthropic), "sk-ant-key")
        XCTAssertEqual(backend.readCallCount, 1, "Reading multiple providers must hit the consolidated Keychain item only once")
    }

    func testLegacyPerProviderItemsAutoMigrateAndDeleteOldEntriesOnlyAfterWriteSucceeds() throws {
        let backend = FakeKeychainBackend()
        backend.seed(account: AIProviderKind.google.rawValue, data: Data("AIza-legacy".utf8))
        backend.seed(account: AIProviderKind.openai.rawValue, data: Data("sk-legacy".utf8))

        let store = KeychainAPIKeyStore(backend: backend)
        XCTAssertTrue(store.hasLegacyItemMetadata())
        XCTAssertFalse(store.hasConsolidatedItemMetadata())

        // Simulate write failure first: legacy items must remain intact.
        backend.failWriteOnConsolidated = true
        XCTAssertThrowsError(try store.loadAllKeysUncached())
        XCTAssertTrue(backend.allStoredAccounts().contains(AIProviderKind.google.rawValue))
        XCTAssertTrue(backend.allStoredAccounts().contains(AIProviderKind.openai.rawValue))
        XCTAssertFalse(backend.allStoredAccounts().contains(KeychainAPIKeyStore.consolidatedAccount))

        // Now allow write: migrates into consolidated item and deletes legacy entries.
        backend.failWriteOnConsolidated = false
        let result = try store.loadAllKeysUncached()
        XCTAssertEqual(result.keys[.google], "AIza-legacy")
        XCTAssertEqual(result.keys[.openai], "sk-legacy")
        XCTAssertEqual(backend.allStoredAccounts(), [KeychainAPIKeyStore.consolidatedAccount])
    }

    func testEmptyKeychainDoesNotWriteEmptyConsolidatedItem() throws {
        let backend = FakeKeychainBackend()
        let store = KeychainAPIKeyStore(backend: backend)

        let result = try store.loadAllKeysUncached()
        XCTAssertTrue(result.keys.isEmpty)
        XCTAssertEqual(backend.writeCallCount, 0)
        XCTAssertFalse(store.hasConsolidatedItemMetadata())
    }

    // MARK: - Local Encrypted File Security Invariants

    func testLocalEncryptedFileUses0600PermissionsExcludesBackupAndWritesAtomically() throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("api-keys.enc")
        let identity = MutableDeviceIdentity(uuid: "device-uuid-A", username: "matthew")
        let store = LocalEncryptedAPIKeyStore(fileURL: fileURL, deviceIdentity: identity)

        try store.saveAllKeys([
            .google: "AIza-local-1",
            .openai: "sk-local-2",
            .openrouter: "sk-or-local-3"
        ])

        XCTAssertTrue(store.fileExists)
        // Verify no raw secrets leak in ciphertext.
        let rawCipher = String(decoding: try Data(contentsOf: fileURL), as: UTF8.self)
        XCTAssertFalse(rawCipher.contains("AIza-local-1"))
        XCTAssertFalse(rawCipher.contains("sk-local-2"))

        // Verify POSIX 0600 permissions.
        let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(perms, 0o600)

        // Verify Time Machine exclusion.
        let resourceValues = try fileURL.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(resourceValues.isExcludedFromBackup, true)

        // Verify atomic replacement leaves no temp files behind.
        try store.saveAllKeys([.google: "AIza-updated"])
        let dirContents = try FileManager.default.contentsOfDirectory(atPath: tempDir.path)
        XCTAssertEqual(dirContents, ["api-keys.enc"])

        let reloaded = try store.loadAllKeys()
        XCTAssertEqual(reloaded, [.google: "AIza-updated"])
    }

    // MARK: - Device / Account Change Graceful Degradation & Persistent Notice

    func testDeviceOrAccountChangeDegradesOfflineAndShowsResetAPINoticeRespectingQuizProtection() async throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("api-keys.enc")
        let identity = MutableDeviceIdentity(uuid: "mac-old", username: "alice")
        let localStore = LocalEncryptedAPIKeyStore(fileURL: fileURL, deviceIdentity: identity)
        try localStore.saveAllKeys([.google: "AIza-saved-on-old-mac"])

        // Simulate migrating to a new Mac (UUID changed).
        identity.update(uuid: "mac-new")

        let dbURL = tempDir.appendingPathComponent("user.sqlite")
        let service = try ReadingService(
            userDBPath: dbURL.path,
            aiTransport: FailingTransport()
        )
        _ = try service.importArticle(title: "Offline Sample", rawBody: "Reading remains completely functional offline.")
        _ = try service.saveAISettingsConfig(AISettingsConfig(queue: [
            AIModelConfig(provider: .google, modelId: "gemini-2.5-flash")
        ]))

        let dualStore = DualModeAPIKeyStore(
            keychainStore: KeychainAPIKeyStore(backend: FakeKeychainBackend()),
            localFileStore: localStore,
            preferencesStore: InMemoryAPIKeyStoragePreferencesStore(storageMode: .localEncryptedFile),
            currentAppVersion: "1.2.0"
        )
        let appState = AppState(service: service, apiKeyStorageStore: dualStore)

        // Health check on launch emits the persistent "請重設 API" notice without crashing.
        guard let notice = appState.sidebarNotices.items.first(where: { $0.id == AppState.resetAPIKeyNoticeId }) else {
            return XCTFail("Expected persistent '請重設 API' sidebar notice on decryption failure")
        }
        guard case .toast(let badge, let title, let description, let action, let seconds) = notice.payload else {
            return XCTFail("Expected toast payload, got \(notice.payload)")
        }
        XCTAssertEqual(badge, .error)
        XCTAssertEqual(title, "請重設 API")
        XCTAssertTrue(description.contains("本機加密檔"))
        XCTAssertEqual(action?.title, "前往設定")
        XCTAssertTrue(notice.showsCloseButton)
        XCTAssertNil(seconds)

        // AI translation gracefully returns nil offline (reading unaffected).
        let article = try XCTUnwrap(appState.articles.first)
        let translated = await appState.translateFocusUnitWithAI(articleId: article.id, focusIndex: 0)
        XCTAssertNil(translated)

        // Clicking "前往設定" navigates to Settings -> AI tab.
        appState.destination = .articles
        appState.selectedSettingsTab = .appearance
        appState.sidebarNotices.handleSecondaryAction(id: AppState.resetAPIKeyNoticeId)
        XCTAssertEqual(appState.destination, .settings)
        XCTAssertEqual(appState.selectedSettingsTab, .ai)

        // Verify unfinished quiz exit protection is respected when clicking "前往設定".
        _ = try service.collectActiveWord(lemma: "reading")
        _ = try service.collectActiveWord(lemma: "patience")
        appState.startQuiz()
        _ = appState.rateCurrentQuizCard(.good)
        XCTAssertTrue(appState.hasUnfinishedActiveQuizProgress)
        appState.destination = .quiz
        appState.sidebarNotices.handleSecondaryAction(id: AppState.resetAPIKeyNoticeId)
        XCTAssertTrue(appState.showQuizExitConfirmModal)
        XCTAssertEqual(appState.pendingQuizExitAction, .openSettingsTab(.ai))

        // Simulate macOS username change as well: recovery write lets user paste a fresh key cleanly.
        identity.update(uuid: "mac-new", username: "bob")
        appState.saveAPIKey("AIza-new-key-after-reset", for: .google)
        XCTAssertEqual(try localStore.apiKey(for: .google), "AIza-new-key-after-reset")
        XCTAssertNil(appState.sidebarNotices.items.first(where: { $0.id == AppState.resetAPIKeyNoticeId }))
    }

    // MARK: - #202-3 & #203-1 Keychain Silent Probe & Version Sync Unit Tests

    func testProbeSilentLoadAndRequiresInteractiveAuthorization() throws {
        // 1. Empty Keychain
        let emptyBackend = FakeKeychainBackend()
        let emptyStore = KeychainAPIKeyStore(backend: emptyBackend)
        XCTAssertEqual(emptyStore.probeSilentLoad(), .noKeys)
        XCTAssertFalse(emptyStore.probeRequiresInteractiveAuthorization())

        // 2. Consolidated item, permanently allowed
        let allowedBackend = FakeKeychainBackend()
        let payload = try JSONEncoder().encode(["google": "AIza-silent"])
        allowedBackend.seed(account: KeychainAPIKeyStore.consolidatedAccount, data: payload)
        allowedBackend.readRequiresInteraction = false
        let allowedStore = KeychainAPIKeyStore(backend: allowedBackend)
        XCTAssertFalse(allowedStore.probeRequiresInteractiveAuthorization())
        XCTAssertEqual(allowedStore.probeSilentLoad(), .loadedSilently([.google: "AIza-silent"]))
        XCTAssertTrue(allowedStore.hasLoadedMemoryCache)

        // 3. Consolidated item, locked (errSecInteractionNotAllowed)
        let lockedBackend = FakeKeychainBackend()
        lockedBackend.seed(account: KeychainAPIKeyStore.consolidatedAccount, data: payload)
        lockedBackend.nextReadStatus = errSecInteractionNotAllowed
        let lockedStore = KeychainAPIKeyStore(backend: lockedBackend)
        XCTAssertTrue(lockedStore.probeRequiresInteractiveAuthorization())
        XCTAssertEqual(lockedStore.probeSilentLoad(), .requiresInteractiveAuth)
        XCTAssertFalse(lockedStore.hasLoadedMemoryCache)

        // 4. Legacy per-provider item, permanently allowed (migrates silently)
        let legacyAllowedBackend = FakeKeychainBackend()
        legacyAllowedBackend.seed(account: AIProviderKind.google.rawValue, data: Data("AIza-legacy-ok".utf8))
        legacyAllowedBackend.readRequiresInteraction = false
        let legacyAllowedStore = KeychainAPIKeyStore(backend: legacyAllowedBackend)
        XCTAssertFalse(legacyAllowedStore.probeRequiresInteractiveAuthorization())
        XCTAssertEqual(legacyAllowedStore.probeSilentLoad(), .loadedSilently([.google: "AIza-legacy-ok"]))
        XCTAssertEqual(legacyAllowedBackend.allStoredAccounts(), [KeychainAPIKeyStore.consolidatedAccount])

        // 5. Legacy per-provider item, locked
        let legacyLockedBackend = FakeKeychainBackend()
        legacyLockedBackend.seed(account: AIProviderKind.google.rawValue, data: Data("AIza-legacy-locked".utf8))
        legacyLockedBackend.nextReadStatus = errSecInteractionNotAllowed
        let legacyLockedStore = KeychainAPIKeyStore(backend: legacyLockedBackend)
        XCTAssertTrue(legacyLockedStore.probeRequiresInteractiveAuthorization())
        XCTAssertEqual(legacyLockedStore.probeSilentLoad(), .requiresInteractiveAuth)
        XCTAssertFalse(legacyLockedStore.hasLoadedMemoryCache)
    }

    func testDualModeSetAPIKeyMarksCurrentVersionAuthorizedAndClearsWhenLastKeyDeleted() throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let backend = FakeKeychainBackend()
        let prefs = InMemoryAPIKeyStoragePreferencesStore(storageMode: .keychain, authorizedKeychainAppVersion: nil)
        let dualStore = DualModeAPIKeyStore(
            keychainStore: KeychainAPIKeyStore(backend: backend),
            localFileStore: LocalEncryptedAPIKeyStore(
                fileURL: tempDir.appendingPathComponent("api-keys.enc"),
                deviceIdentity: MutableDeviceIdentity(uuid: "mac-u", username: "bob")
            ),
            preferencesStore: prefs,
            currentAppVersion: "2.1.0"
        )

        try dualStore.setAPIKey("AIza-first", for: .google)
        XCTAssertEqual(prefs.authorizedKeychainAppVersion, "2.1.0")

        // Deleting the only key leaves no Keychain items and clears authorized version.
        try dualStore.setAPIKey(nil, for: .google)
        XCTAssertNil(prefs.authorizedKeychainAppVersion)
        XCTAssertFalse(dualStore.keychainStore.hasAnyItemMetadata())
    }
}
