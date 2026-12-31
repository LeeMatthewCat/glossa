import AppKit
import Foundation
import ReadingCore
import Security
import SwiftUI
import XCTest
@testable import ReadingApp
import ReadingTestSupport

/// Phase 7-5.5 flow tests (#199, extended by #200 and #201).
@MainActor
final class Phase755APIKeyStorageFlowTests: XCTestCase {

    // MARK: - Scripted Test Doubles

    private final class ScriptedKeychainBackend: KeychainBackend, @unchecked Sendable {
        private let lock = NSLock()
        private var items: [String: Data] = [:]
        private var readQueue: [KeychainReadOutcome] = []
        var onReadAttempt: (@Sendable (Int, Bool) -> Void)? = nil
        var readCallCount = 0
        var writeCallCount = 0
        var deleteCallCount = 0
        var defaultReadRequiresInteraction = false
        var nextWriteStatus: OSStatus? = nil
        var nextDeleteStatus: OSStatus? = nil
        private(set) var readAllowInteractionFlags: [Bool] = []

        private func key(service: String, account: String) -> String { "\(service)::\(account)" }

        func seedConsolidated(_ keys: [AIProviderKind: String]) {
            let raw = Dictionary(uniqueKeysWithValues: keys.map { ($0.key.rawValue, $0.value) })
            let data = try! JSONEncoder().encode(raw)
            lock.withLock {
                items[key(service: KeychainAPIKeyStore.defaultServiceName, account: KeychainAPIKeyStore.consolidatedAccount)] = data
            }
        }

        func seedLegacy(provider: AIProviderKind, value: String) {
            lock.withLock {
                items[key(service: KeychainAPIKeyStore.defaultServiceName, account: provider.rawValue)] = Data(value.utf8)
            }
        }

        func enqueueReadOutcomes(_ outcomes: [KeychainReadOutcome]) {
            lock.withLock { readQueue = outcomes }
        }

        func allAccounts() -> Set<String> {
            let prefix = "\(KeychainAPIKeyStore.defaultServiceName)::"
            return lock.withLock {
                Set(items.keys.compactMap { $0.hasPrefix(prefix) ? String($0.dropFirst(prefix.count)) : nil })
            }
        }

        func itemExists(service: String, account: String) -> Bool {
            lock.withLock { items[key(service: service, account: account)] != nil }
        }

        func readItem(service: String, account: String, allowUserInteraction: Bool) -> KeychainReadOutcome {
            let (callIndex, scripted, callback, reqInteract, fallbackData) = lock.withLock {
                () -> (Int, KeychainReadOutcome?, (@Sendable (Int, Bool) -> Void)?, Bool, Data?) in
                readCallCount += 1
                readAllowInteractionFlags.append(allowUserInteraction)
                let next = readQueue.isEmpty ? nil : readQueue.removeFirst()
                return (
                    readCallCount,
                    next,
                    onReadAttempt,
                    defaultReadRequiresInteraction,
                    items[key(service: service, account: account)]
                )
            }
            callback?(callIndex, allowUserInteraction)
            if let scripted {
                return scripted
            }
            guard let fallbackData else {
                return KeychainReadOutcome(result: .notFound, requiredUserInteraction: false)
            }
            return KeychainReadOutcome(
                result: .found(fallbackData),
                requiredUserInteraction: allowUserInteraction && reqInteract
            )
        }

        func writeItem(service: String, account: String, label: String, data: Data) -> OSStatus {
            lock.withLock {
                writeCallCount += 1
                if let nextWriteStatus { return nextWriteStatus }
                items[key(service: service, account: account)] = data
                return errSecSuccess
            }
        }

        func deleteItem(service: String, account: String) -> OSStatus {
            lock.withLock {
                deleteCallCount += 1
                if let nextDeleteStatus { return nextDeleteStatus }
                items.removeValue(forKey: key(service: service, account: account))
                return errSecSuccess
            }
        }
    }

    private final class ReadAttemptRecorder: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [(callIndex: Int, allowUI: Bool, guideState: KeychainSyncGuideState)] = []

        func attach(to backend: ScriptedKeychainBackend, observing appState: AppState) {
            backend.onReadAttempt = { [weak self, weak appState] callIndex, allowUI in
                guard let self else { return }
                let state: KeychainSyncGuideState
                if Thread.isMainThread {
                    state = MainActor.assumeIsolated { appState?.keychainSyncGuideState ?? .hidden }
                } else {
                    state = DispatchQueue.main.sync { appState?.keychainSyncGuideState ?? .hidden }
                }
                self.lock.withLock {
                    self.entries.append((callIndex, allowUI, state))
                }
            }
        }

        func snapshot() -> [(callIndex: Int, allowUI: Bool, guideState: KeychainSyncGuideState)] {
            lock.withLock { entries }
        }
    }

    private struct StaticDeviceIdentity: DeviceIdentityProviding {
        let uuid: String
        let username: String
        func hardwareUUID() -> String { uuid }
        func accountUsername() -> String { username }
    }

    private final class StubAITransport: AIHTTPTransport, @unchecked Sendable {
        private let lock = NSLock()
        private var _requestCount = 0
        var requestCount: Int { lock.withLock { _requestCount } }

        func send(_ request: URLRequest) async throws -> AIHTTPResponse {
            lock.withLock { _requestCount += 1 }
            let urlStr = request.url?.absoluteString ?? ""
            if request.httpMethod?.uppercased() == "GET", urlStr.contains("/models") {
                let modelsJSON = #"{"models":[{"name":"models/gemini-2.5-flash","displayName":"Gemini 2.5 Flash","inputTokenLimit":1048576,"supportedGenerationMethods":["generateContent"]}]}"#
                return AIHTTPResponse(statusCode: 200, data: Data(modelsJSON.utf8))
            }
            let ok = #"{"candidates":[{"content":{"parts":[{"text":"翻譯結果"}]}}]}"#
            return AIHTTPResponse(statusCode: 200, data: Data(ok.utf8))
        }
    }

    private func makeFixture(
        mode: APIKeyStorageMode = .keychain,
        authorizedVersion: String? = nil,
        currentVersion: String = "2.0.0",
        seedKeychain: [AIProviderKind: String]? = [.google: "AIza-test"],
        clock: MutableClock = MutableClock(Date(timeIntervalSince1970: 1_765_000_000))
    ) throws -> (appState: AppState, service: ReadingService, backend: ScriptedKeychainBackend, localStore: LocalEncryptedAPIKeyStore, prefsStore: InMemoryAPIKeyStoragePreferencesStore, transport: StubAITransport, tempDir: URL) {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("phase755-flow-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let backend = ScriptedKeychainBackend()
        if let seedKeychain, !seedKeychain.isEmpty {
            backend.seedConsolidated(seedKeychain)
        }
        let localStore = LocalEncryptedAPIKeyStore(
            fileURL: tempDir.appendingPathComponent("api-keys.enc"),
            deviceIdentity: StaticDeviceIdentity(uuid: "test-mac", username: "tester")
        )
        let prefsStore = InMemoryAPIKeyStoragePreferencesStore(
            storageMode: mode,
            authorizedKeychainAppVersion: authorizedVersion
        )
        let dualStore = DualModeAPIKeyStore(
            keychainStore: KeychainAPIKeyStore(backend: backend),
            localFileStore: localStore,
            preferencesStore: prefsStore,
            currentAppVersion: currentVersion
        )
        let transport = StubAITransport()
        let service = try ReadingService(
            userDBPath: tempDir.appendingPathComponent("user.sqlite").path,
            aiTransport: transport,
            apiKeyStore: dualStore,
            now: { clock.now }
        )
        _ = try service.importArticle(title: "Sample", rawBody: "Quiet tools protect focus.")
        _ = try service.saveAISettingsConfig(AISettingsConfig(queue: [
            AIModelConfig(provider: .google, modelId: "gemini-2.5-flash")
        ]))
        let appState = AppState(service: service, apiKeyStorageStore: dualStore)
        appState.preKeychainPromptYieldNanoseconds = 0
        appState.postCheck1SettleNanoseconds = 0
        return (appState, service, backend, localStore, prefsStore, transport, tempDir)
    }

    // MARK: - #199 Trigger Conditions & Theme Mapping

    func testPostUpdateGuideTriggersOnlyInKeychainModeWithUnverifiedVersionAndConfiguredKeys() throws {
        // 1. Unauthorized keychain mode with locked item -> triggers
        let f1 = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f1.tempDir) }
        f1.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false)
        ])
        XCTAssertTrue(f1.appState.shouldTriggerPostUpdateKeychainGuide())

        // 2. Already authorized for current version & permanently allowed -> never triggers
        let f2 = try makeFixture(mode: .keychain, authorizedVersion: "2.0.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f2.tempDir) }
        f2.backend.defaultReadRequiresInteraction = false
        XCTAssertFalse(f2.appState.shouldTriggerPostUpdateKeychainGuide())

        // 2b. Same version, but re-signed / ACL reset (silent probe returns interaction required) -> triggers!
        let f2b = try makeFixture(mode: .keychain, authorizedVersion: "2.0.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f2b.tempDir) }
        f2b.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false)
        ])
        XCTAssertTrue(f2b.appState.shouldTriggerPostUpdateKeychainGuide())

        // 2c. Older authorizedVersion, but macOS already permanently allows this binary -> never triggers!
        let f2c = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f2c.tempDir) }
        f2c.backend.defaultReadRequiresInteraction = false
        XCTAssertFalse(f2c.appState.shouldTriggerPostUpdateKeychainGuide())

        // 3. Local encrypted file mode -> never triggers
        let f3 = try makeFixture(mode: .localEncryptedFile, authorizedVersion: nil, currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f3.tempDir) }
        XCTAssertFalse(f3.appState.shouldTriggerPostUpdateKeychainGuide())

        // 4. Keychain mode with zero items -> never triggers
        let f4 = try makeFixture(mode: .keychain, authorizedVersion: nil, currentVersion: "2.0.0", seedKeychain: nil)
        defer { try? FileManager.default.removeItem(at: f4.tempDir) }
        XCTAssertFalse(f4.appState.shouldTriggerPostUpdateKeychainGuide())

        // 5. Keychain mode with locked items but all models disabled -> never triggers
        let f5 = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f5.tempDir) }
        f5.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false)
        ])
        f5.appState.saveAISettings(AISettingsConfig(queue: [
            AIModelConfig(provider: .google, modelId: "gemini-2.5-flash", isEnabled: false)
        ]))
        XCTAssertFalse(f5.appState.shouldTriggerPostUpdateKeychainGuide())
    }

    func testGuideStyleMapsThemesAndRendersAcrossAllThreeThemes() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)

        XCTAssertEqual(KeychainSyncGuideStyle.resolve(for: .light), .light)
        XCTAssertEqual(KeychainSyncGuideStyle.resolve(for: .paper), .light)
        XCTAssertEqual(KeychainSyncGuideStyle.resolve(for: .dark), .dark)

        for theme in [AppTheme.light, AppTheme.paper, AppTheme.dark] {
            let palette = ThemePalette.forTheme(theme)
            let hosting = NSHostingView(
                rootView: KeychainSyncGuideOverlayView(
                    theme: theme,
                    palette: palette
                )
                .frame(width: 1220, height: 820)
                .preferredColorScheme(palette.colorScheme)
            )
            hosting.frame = NSRect(origin: .zero, size: NSSize(width: 1220, height: 820))
            hosting.layoutSubtreeIfNeeded()
            hosting.displayIfNeeded()
            XCTAssertGreaterThan(hosting.fittingSize.width, 0)
            XCTAssertGreaterThan(hosting.fittingSize.height, 0)
        }
    }

    // MARK: - #199 Two-Check Verification State Machine

    func testTwoCheckAlwaysAllowOnFirstPromptAutoDismissesAndPersistsAuthorizedVersion() async throws {
        let f = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f.tempDir) }

        let payload = try JSONEncoder().encode(["google": "AIza-test"])
        // Silent pre-check requires interaction; Check 1 interactive; Check 2 silent probe passes -> Always Allow!
        f.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: false)
        ])

        let article = try XCTUnwrap(f.appState.articles.first)
        let translated = await f.appState.translateFocusUnitWithAI(articleId: article.id, focusIndex: 0)
        XCTAssertNotNil(translated)
        XCTAssertEqual(f.backend.readAllowInteractionFlags, [false, true, false])
        XCTAssertEqual(f.prefsStore.authorizedKeychainAppVersion, "2.0.0")
        XCTAssertEqual(f.appState.keychainSyncGuideState, .hidden)
        XCTAssertNil(f.appState.keychainDeniedFallbackContext)
        XCTAssertFalse(f.appState.shouldTriggerPostUpdateKeychainGuide())
    }

    func testTwoCheckSingleAllowOnCheck1TriggersSilentCheck2AndOpensFallbackWithoutExtraPrompt() async throws {
        let f = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f.tempDir) }

        let payload = try JSONEncoder().encode(["google": "AIza-test"])
        // Silent pre-check locked; Check 1 prompted (single Allow); Check 2 silent probe returns errSecInteractionNotAllowed -> fallback immediately without extra OS prompts.
        f.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true),
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false)
        ])

        let ok = await f.appState.performPostUpdateKeychainAuthorization()
        XCTAssertFalse(ok)
        XCTAssertEqual(f.backend.readCallCount, 3)
        XCTAssertEqual(f.backend.readAllowInteractionFlags, [false, true, false])
        XCTAssertEqual(f.appState.keychainSyncGuideState, .hidden)
        XCTAssertEqual(f.appState.keychainDeniedFallbackContext, .postUpdateAuth)

        // Clicking Retry in fallback modal clears cooldown and succeeds when user clicks Always Allow.
        f.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: false)
        ])
        await f.appState.retryKeychainAuthorizationFromFallbackModal()
        XCTAssertEqual(f.backend.readCallCount, 6)
        XCTAssertEqual(f.backend.readAllowInteractionFlags, [false, true, false, false, true, false])
        XCTAssertEqual(f.prefsStore.authorizedKeychainAppVersion, "2.0.0")
        XCTAssertNil(f.appState.keychainDeniedFallbackContext)
    }

    func testDenyOrTwiceSingleAllowDismissesGuideAndOpensFallbackContextWithCooldown() async throws {
        // Case 1: Denied on first prompt
        let f1 = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f1.tempDir) }

        f1.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false),
            KeychainReadOutcome(result: .authFailed(status: errSecUserCanceled), requiredUserInteraction: true)
        ])

        let ok1 = await f1.appState.performPostUpdateKeychainAuthorization()
        XCTAssertFalse(ok1)
        XCTAssertEqual(f1.appState.keychainSyncGuideState, .hidden)
        XCTAssertEqual(f1.appState.keychainDeniedFallbackContext, .postUpdateAuth)
        XCTAssertNil(f1.prefsStore.authorizedKeychainAppVersion == "2.0.0" ? "2.0.0" : nil)
        XCTAssertTrue(f1.service.aiOrchestrator.isKeyReadFailureCoolingDown(for: .google))

        // Case 2: Single "Allow" -> silent Check 2 returns errSecInteractionNotAllowed -> opens fallback immediately.
        let f2 = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f2.tempDir) }

        let payload = try JSONEncoder().encode(["google": "AIza-test"])
        f2.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true),
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false)
        ])

        let ok2 = await f2.appState.performPostUpdateKeychainAuthorization()
        XCTAssertFalse(ok2)
        XCTAssertEqual(f2.backend.readCallCount, 3)
        XCTAssertEqual(f2.backend.readAllowInteractionFlags, [false, true, false])
        XCTAssertEqual(f2.appState.keychainSyncGuideState, .hidden)
        XCTAssertEqual(f2.appState.keychainDeniedFallbackContext, .postUpdateAuth)
        XCTAssertNotEqual(f2.prefsStore.authorizedKeychainAppVersion, "2.0.0")
        XCTAssertTrue(f2.service.aiOrchestrator.isKeyReadFailureCoolingDown(for: .google))
    }

    func testNoPrivacyPermissionAPIsUsedInReadingApp() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let appDir = repoRoot.appendingPathComponent("Sources/ReadingApp", isDirectory: true)
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: appDir, includingPropertiesForKeys: nil))
        let forbidden = ["CGWindowListCopyWindowInfo", "AXIsProcessTrusted", "CGRequestScreenCaptureAccess"]
        for case let file as URL in enumerator where file.pathExtension == "swift" {
            let content = try String(contentsOf: file, encoding: .utf8)
            for api in forbidden {
                XCTAssertFalse(content.contains(api), "\(file.lastPathComponent) must not call privacy-gated API \(api)")
            }
        }
    }

    // MARK: - #200 Settings「資料與安全」Dual-Card Switcher & Migration

    func testSettingsDataAndSecurityRendersAcrossAllThreeThemes() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)

        let f = try makeFixture(mode: .keychain)
        defer { try? FileManager.default.removeItem(at: f.tempDir) }

        XCTAssertEqual(SettingsTab.dataBackup.displayTitle, "資料與安全")
        f.appState.selectedSettingsTab = .dataBackup

        for theme in [AppTheme.light, AppTheme.paper, AppTheme.dark] {
            f.appState.updatePreferences { $0.theme = theme }
            let hosting = NSHostingView(
                rootView: SettingsView(appState: f.appState)
                    .preferredColorScheme(f.appState.palette.colorScheme)
            )
            hosting.frame = NSRect(origin: .zero, size: NSSize(width: 960, height: 780))
            hosting.layoutSubtreeIfNeeded()
            hosting.displayIfNeeded()
            XCTAssertGreaterThan(hosting.fittingSize.width, 0)
            XCTAssertGreaterThan(hosting.fittingSize.height, 0)
        }
    }

    func testSwitchLocalFileToKeychainMovesKeysDeletesFileAndPreservesOnCancel() async throws {
        let f = try makeFixture(mode: .localEncryptedFile, seedKeychain: nil)
        defer { try? FileManager.default.removeItem(at: f.tempDir) }

        try f.localStore.saveAllKeys([.google: "AIza-move", .openai: "sk-move"])
        XCTAssertTrue(f.localStore.fileExists)

        // Failed / canceled write keeps local file mode and file intact.
        f.backend.nextWriteStatus = errSecUserCanceled
        await f.appState.switchAPIKeyStorageMode(to: .keychain)
        XCTAssertEqual(f.appState.apiKeyStorageMode, .localEncryptedFile)
        XCTAssertTrue(f.localStore.fileExists)
        XCTAssertTrue(f.backend.allAccounts().isEmpty)

        // Successful write consolidates keys in Keychain, deletes local file, refreshes cache, and shows toast without ×.
        f.backend.nextWriteStatus = nil
        await f.appState.switchAPIKeyStorageMode(to: .keychain)
        XCTAssertEqual(f.appState.apiKeyStorageMode, .keychain)
        XCTAssertEqual(f.prefsStore.storageMode, .keychain)
        XCTAssertFalse(f.localStore.fileExists)
        XCTAssertEqual(f.backend.allAccounts(), [KeychainAPIKeyStore.consolidatedAccount])
        XCTAssertEqual(try f.service.apiKey(for: .google), "AIza-move")
        XCTAssertEqual(try f.service.apiKey(for: .openai), "sk-move")

        let toast = try XCTUnwrap(f.appState.sidebarNotices.items.first)
        guard case .toast(let badge, let title, _, let action, let seconds) = toast.payload else {
            return XCTFail("Expected toast notice")
        }
        XCTAssertEqual(badge, .success)
        XCTAssertEqual(title, "API 已切換至鑰匙圈")
        XCTAssertNil(action)
        XCTAssertNotNil(seconds)
        XCTAssertFalse(toast.showsCloseButton)
    }

    func testSwitchKeychainToLocalFileAuthorizedMovesKeysDeletesAllKeychainItemsAndShowsToast() async throws {
        let f = try makeFixture(
            mode: .keychain,
            authorizedVersion: "2.0.0",
            currentVersion: "2.0.0",
            seedKeychain: [.google: "AIza-kc", .anthropic: "sk-ant-kc"]
        )
        defer { try? FileManager.default.removeItem(at: f.tempDir) }
        // Also leave a legacy item to verify complete zero-duplicate cleanup.
        f.backend.seedLegacy(provider: .openai, value: "sk-old-legacy")

        await f.appState.switchAPIKeyStorageMode(to: .localEncryptedFile)
        XCTAssertEqual(f.appState.apiKeyStorageMode, .localEncryptedFile)
        XCTAssertEqual(f.prefsStore.storageMode, .localEncryptedFile)
        XCTAssertNil(f.prefsStore.authorizedKeychainAppVersion, "Leaving Keychain mode must clear stale authorized version")
        XCTAssertTrue(f.localStore.fileExists)
        XCTAssertTrue(f.backend.allAccounts().isEmpty, "Old Keychain items must be completely cleared")
        XCTAssertEqual(try f.service.apiKey(for: .google), "AIza-kc")
        XCTAssertEqual(try f.service.apiKey(for: .anthropic), "sk-ant-kc")

        let toast = try XCTUnwrap(f.appState.sidebarNotices.items.first)
        guard case .toast(let badge, let title, _, let action, let seconds) = toast.payload else {
            return XCTFail("Expected toast notice")
        }
        XCTAssertEqual(badge, .success)
        XCTAssertEqual(title, "API 已切換至加密檔")
        XCTAssertNil(action)
        XCTAssertNotNil(seconds)
        XCTAssertFalse(toast.showsCloseButton)
    }

    func testSwitchKeychainToLocalFileRollsBackOnKeychainDeleteFailure() async throws {
        let f = try makeFixture(
            mode: .keychain,
            authorizedVersion: "2.0.0",
            currentVersion: "2.0.0",
            seedKeychain: [.google: "AIza-kc"]
        )
        defer { try? FileManager.default.removeItem(at: f.tempDir) }

        f.backend.nextDeleteStatus = errSecInternalComponent
        await f.appState.switchAPIKeyStorageMode(to: .localEncryptedFile)

        XCTAssertEqual(f.appState.apiKeyStorageMode, .keychain)
        XCTAssertEqual(f.prefsStore.storageMode, .keychain)
        XCTAssertFalse(f.localStore.fileExists, "Newly written local file must be rolled back when Keychain delete fails")
        XCTAssertEqual(f.backend.allAccounts(), [KeychainAPIKeyStore.consolidatedAccount])
        if case .toast(let badge, let title, _, _, _) = f.appState.sidebarNotices.items.first?.payload {
            XCTAssertEqual(badge, .error)
            XCTAssertEqual(title, "切換失敗")
        } else {
            XCTFail("Expected failure toast on delete rollback")
        }
    }

    func testZeroKeyBidirectionalSwitchSkipsKeychainReadsAndShowsSuccessToasts() async throws {
        let f = try makeFixture(mode: .keychain, seedKeychain: nil)
        defer { try? FileManager.default.removeItem(at: f.tempDir) }

        await f.appState.switchAPIKeyStorageMode(to: .localEncryptedFile)
        XCTAssertEqual(f.appState.apiKeyStorageMode, .localEncryptedFile)
        XCTAssertEqual(f.backend.readCallCount, 0)
        if case .toast(let badge, let title, _, _, _) = f.appState.sidebarNotices.items.first?.payload {
            XCTAssertEqual(badge, .success)
            XCTAssertEqual(title, "API 已切換至加密檔")
        } else {
            XCTFail("Expected switch-to-local-file toast")
        }

        await f.appState.switchAPIKeyStorageMode(to: .keychain)
        XCTAssertEqual(f.appState.apiKeyStorageMode, .keychain)
        XCTAssertEqual(f.backend.readCallCount, 0)
        XCTAssertEqual(f.backend.writeCallCount, 0)
        if case .toast(let badge, let title, _, _, _) = f.appState.sidebarNotices.items.first?.payload {
            XCTAssertEqual(badge, .success)
            XCTAssertEqual(title, "API 已切換至鑰匙圈")
        } else {
            XCTFail("Expected switch-to-keychain toast")
        }
    }

    // MARK: - #201 Unified Denied Fallback Modal

    func testFallbackModalRendersAcrossAllThreeThemes() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)

        let f = try makeFixture(mode: .keychain)
        defer { try? FileManager.default.removeItem(at: f.tempDir) }

        for theme in [AppTheme.light, AppTheme.paper, AppTheme.dark] {
            f.appState.updatePreferences { $0.theme = theme }
            let hosting = NSHostingView(
                rootView: KeychainDeniedFallbackModalView(appState: f.appState, palette: f.appState.palette)
                    .preferredColorScheme(f.appState.palette.colorScheme)
            )
            hosting.layoutSubtreeIfNeeded()
            hosting.displayIfNeeded()
            XCTAssertGreaterThan(hosting.fittingSize.width, 0)
            XCTAssertGreaterThan(hosting.fittingSize.height, 0)
        }
    }

    func testBothEntryPointsOpenFallbackModalAndRetryClearsCooldownImmediately() async throws {
        let clock = MutableClock(Date(timeIntervalSince1970: 1_765_000_000))
        let payload = try JSONEncoder().encode(["google": "AIza-test"])

        // Entry A: Post-update auth denied -> Retry clears cooldown immediately inside 30s window.
        let fA = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0", clock: clock)
        defer { try? FileManager.default.removeItem(at: fA.tempDir) }

        fA.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false),
            KeychainReadOutcome(result: .authFailed(status: errSecUserCanceled), requiredUserInteraction: true)
        ])
        let okInitial = await fA.appState.performPostUpdateKeychainAuthorization()
        XCTAssertFalse(okInitial)
        XCTAssertEqual(fA.appState.keychainDeniedFallbackContext, .postUpdateAuth)
        XCTAssertTrue(fA.service.aiOrchestrator.isKeyReadFailureCoolingDown(for: .google))

        // Retry immediately (0s elapsed, still inside 30s cooldown) -> clears cooldown & succeeds!
        fA.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: false)
        ])
        await fA.appState.retryKeychainAuthorizationFromFallbackModal()
        XCTAssertNil(fA.appState.keychainDeniedFallbackContext)
        XCTAssertEqual(fA.prefsStore.authorizedKeychainAppVersion, "2.0.0")
        XCTAssertFalse(fA.service.aiOrchestrator.isKeyReadFailureCoolingDown(for: .google))

        // Entry B: Settings switch keychain -> local file denied -> Retry clears cooldown and migrates.
        let fB = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0", clock: clock)
        defer { try? FileManager.default.removeItem(at: fB.tempDir) }

        fB.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false),
            KeychainReadOutcome(result: .authFailed(status: errSecUserCanceled), requiredUserInteraction: true)
        ])
        await fB.appState.switchAPIKeyStorageMode(to: .localEncryptedFile)
        XCTAssertEqual(fB.appState.keychainSyncGuideState, .hidden)
        XCTAssertEqual(fB.appState.keychainDeniedFallbackContext, .switchToLocalFile)
        XCTAssertEqual(fB.appState.apiKeyStorageMode, .keychain)
        XCTAssertTrue(fB.service.aiOrchestrator.isKeyReadFailureCoolingDown(for: .google))

        fB.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true)
        ])
        await fB.appState.retryKeychainAuthorizationFromFallbackModal()
        XCTAssertEqual(fB.appState.keychainSyncGuideState, .hidden)
        XCTAssertNil(fB.appState.keychainDeniedFallbackContext)
        XCTAssertEqual(fB.appState.apiKeyStorageMode, .localEncryptedFile)
        XCTAssertTrue(fB.backend.allAccounts().isEmpty)
        XCTAssertEqual(try fB.service.apiKey(for: .google), "AIza-test")
    }

    func testSwitchKeychainToLocalFileShowsSyncGuideOnlyWhenInteractiveAuthIsRequired() async throws {
        let payload = try JSONEncoder().encode(["google": "AIza-kc"])

        // Case 1: Locked Keychain -> silent probe stays hidden, interactive read displays guide, then auto-hides.
        let fLocked = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: fLocked.tempDir) }

        fLocked.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true)
        ])
        let lockedRecorder = ReadAttemptRecorder()
        lockedRecorder.attach(to: fLocked.backend, observing: fLocked.appState)

        await fLocked.appState.switchAPIKeyStorageMode(to: .localEncryptedFile)
        let lockedObserved = lockedRecorder.snapshot()
        XCTAssertEqual(lockedObserved.map(\.allowUI), [false, true])
        XCTAssertEqual(lockedObserved[0].guideState, .hidden)
        XCTAssertEqual(lockedObserved[1].guideState, .authorizing(attempt: 1))
        XCTAssertEqual(fLocked.appState.keychainSyncGuideState, .hidden)
        XCTAssertEqual(fLocked.appState.apiKeyStorageMode, .localEncryptedFile)
        XCTAssertTrue(fLocked.backend.allAccounts().isEmpty)

        // Case 2: Already permanently allowed Keychain -> silent probe loads directly without flashing guide.
        let fAllowed = try makeFixture(mode: .keychain, authorizedVersion: "2.0.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: fAllowed.tempDir) }

        fAllowed.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: false)
        ])
        let allowedRecorder = ReadAttemptRecorder()
        allowedRecorder.attach(to: fAllowed.backend, observing: fAllowed.appState)

        await fAllowed.appState.switchAPIKeyStorageMode(to: .localEncryptedFile)
        let allowedObserved = allowedRecorder.snapshot()
        XCTAssertEqual(allowedObserved.map(\.allowUI), [false])
        XCTAssertEqual(allowedObserved.map(\.guideState), [.hidden])
        XCTAssertEqual(fAllowed.appState.keychainSyncGuideState, .hidden)
        XCTAssertEqual(fAllowed.appState.apiKeyStorageMode, .localEncryptedFile)
    }

    // MARK: - #205 Keychain -> Local File Abnormal Read Paths

    func testSwitchKeychainToLocalFileShowsErrorToastWhenSilentProbeReportsUnavailable() async throws {
        let f = try makeFixture(
            mode: .keychain,
            authorizedVersion: "1.9.0",
            currentVersion: "2.0.0",
            seedKeychain: [.google: "AIza-kc"]
        )
        defer { try? FileManager.default.removeItem(at: f.tempDir) }

        f.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .error(status: errSecInternalComponent), requiredUserInteraction: false)
        ])
        let recorder = ReadAttemptRecorder()
        recorder.attach(to: f.backend, observing: f.appState)

        await f.appState.switchAPIKeyStorageMode(to: .localEncryptedFile)

        let observed = recorder.snapshot()
        XCTAssertEqual(observed.map(\.allowUI), [false])
        XCTAssertEqual(observed.map(\.guideState), [.hidden])
        XCTAssertEqual(f.appState.keychainSyncGuideState, .hidden)
        XCTAssertFalse(f.appState.isSwitchingAPIKeyStorageMode)
        XCTAssertEqual(f.appState.apiKeyStorageMode, .keychain)
        XCTAssertEqual(f.prefsStore.storageMode, .keychain)
        XCTAssertNil(f.appState.keychainDeniedFallbackContext)
        XCTAssertFalse(f.localStore.fileExists)
        XCTAssertEqual(f.backend.allAccounts(), [KeychainAPIKeyStore.consolidatedAccount])
        if case .toast(let badge, let title, let description, _, _) = f.appState.sidebarNotices.items.first?.payload {
            XCTAssertEqual(badge, .error)
            XCTAssertEqual(title, "切換失敗")
            XCTAssertFalse(description.isEmpty)
        } else {
            XCTFail("Expected failure toast when silent probe reports unavailable")
        }
    }

    func testSwitchKeychainToLocalFileCompletesCleanlyWithoutGuideWhenSilentProbeReportsNoKeys() async throws {
        let f = try makeFixture(
            mode: .keychain,
            authorizedVersion: "1.9.0",
            currentVersion: "2.0.0",
            seedKeychain: nil
        )
        defer { try? FileManager.default.removeItem(at: f.tempDir) }

        // Legacy metadata exists without a consolidated item so probeSilentLoad() runs and
        // returns `.noKeys` once both consolidated and legacy reads report `.notFound`.
        f.backend.seedLegacy(provider: .google, value: "AIza-legacy")
        XCTAssertTrue(f.appState.dualAPIKeyStore.keychainStore.hasAnyItemMetadata())
        f.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .notFound, requiredUserInteraction: false),
            KeychainReadOutcome(result: .notFound, requiredUserInteraction: false)
        ])
        let recorder = ReadAttemptRecorder()
        recorder.attach(to: f.backend, observing: f.appState)

        await f.appState.switchAPIKeyStorageMode(to: .localEncryptedFile)

        let observed = recorder.snapshot()
        XCTAssertEqual(observed.map(\.allowUI), [false, false])
        XCTAssertTrue(observed.allSatisfy { $0.guideState == .hidden })
        XCTAssertEqual(f.appState.keychainSyncGuideState, .hidden)
        XCTAssertFalse(f.appState.isSwitchingAPIKeyStorageMode)
        XCTAssertEqual(f.appState.apiKeyStorageMode, .localEncryptedFile)
        XCTAssertEqual(f.prefsStore.storageMode, .localEncryptedFile)
        XCTAssertNil(f.prefsStore.authorizedKeychainAppVersion)
        XCTAssertNil(f.appState.keychainDeniedFallbackContext)
        XCTAssertFalse(f.localStore.fileExists)
        XCTAssertTrue(f.backend.allAccounts().isEmpty)
        if case .toast(let badge, let title, _, _, _) = f.appState.sidebarNotices.items.first?.payload {
            XCTAssertEqual(badge, .success)
            XCTAssertEqual(title, "API 已切換至加密檔")
        } else {
            XCTFail("Expected success toast when silent probe reports no keys")
        }
    }

    func testSwitchKeychainToLocalFileShowsErrorToastAndHidesGuideOnInteractiveSystemError() async throws {
        let f = try makeFixture(
            mode: .keychain,
            authorizedVersion: "1.9.0",
            currentVersion: "2.0.0",
            seedKeychain: [.google: "AIza-kc"]
        )
        defer { try? FileManager.default.removeItem(at: f.tempDir) }

        f.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false),
            KeychainReadOutcome(result: .error(status: errSecInternalComponent), requiredUserInteraction: true)
        ])
        let recorder = ReadAttemptRecorder()
        recorder.attach(to: f.backend, observing: f.appState)

        await f.appState.switchAPIKeyStorageMode(to: .localEncryptedFile)

        let observed = recorder.snapshot()
        XCTAssertEqual(observed.map(\.allowUI), [false, true])
        XCTAssertEqual(observed[0].guideState, .hidden)
        XCTAssertEqual(observed[1].guideState, .authorizing(attempt: 1))
        XCTAssertEqual(f.appState.keychainSyncGuideState, .hidden)
        XCTAssertFalse(f.appState.isSwitchingAPIKeyStorageMode)
        XCTAssertEqual(f.appState.apiKeyStorageMode, .keychain)
        XCTAssertEqual(f.prefsStore.storageMode, .keychain)
        XCTAssertNil(f.appState.keychainDeniedFallbackContext)
        XCTAssertFalse(f.service.aiOrchestrator.isKeyReadFailureCoolingDown(for: .google))
        XCTAssertFalse(f.localStore.fileExists)
        XCTAssertEqual(f.backend.allAccounts(), [KeychainAPIKeyStore.consolidatedAccount])
        if case .toast(let badge, let title, let description, _, _) = f.appState.sidebarNotices.items.first?.payload {
            XCTAssertEqual(badge, .error)
            XCTAssertEqual(title, "切換失敗")
            XCTAssertFalse(description.isEmpty)
        } else {
            XCTFail("Expected failure toast on interactive non-denial system error")
        }
    }

    func testSkipMigrationSwitchesToEmptyLocalFileAndShowsRepasteToast() async throws {
        let f = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f.tempDir) }

        f.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false),
            KeychainReadOutcome(result: .authFailed(status: errSecUserCanceled), requiredUserInteraction: true)
        ])
        await f.appState.switchAPIKeyStorageMode(to: .localEncryptedFile)
        XCTAssertEqual(f.appState.keychainSyncGuideState, .hidden)
        XCTAssertEqual(f.appState.keychainDeniedFallbackContext, .switchToLocalFile)

        let readsBeforeSkip = f.backend.readCallCount
        f.appState.switchToLocalEncryptedFileSkippingMigrationFromFallbackModal()

        XCTAssertNil(f.appState.keychainDeniedFallbackContext)
        XCTAssertEqual(f.appState.apiKeyStorageMode, .localEncryptedFile)
        XCTAssertEqual(f.backend.readCallCount, readsBeforeSkip, "Skip-migration switch must not unlock Keychain")
        XCTAssertTrue(f.localStore.fileExists)
        XCTAssertTrue(try f.localStore.loadAllKeys().isEmpty)
        XCTAssertNil(try f.service.apiKey(for: .google))

        let toast = try XCTUnwrap(f.appState.sidebarNotices.items.first)
        guard case .toast(let badge, let title, let description, let action, let seconds) = toast.payload else {
            return XCTFail("Expected toast payload")
        }
        XCTAssertEqual(badge, .success)
        XCTAssertEqual(title, "API 已切換至加密檔")
        XCTAssertTrue(description.contains("AI 模型"))
        XCTAssertNil(action)
        XCTAssertNotNil(seconds)
        XCTAssertFalse(toast.showsCloseButton)
    }

    func testSkipOfflineKeeps30SecondCooldownAndRecoversAfterCooldownExpires() async throws {
        let clock = MutableClock(Date(timeIntervalSince1970: 1_765_000_000))
        let f = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0", clock: clock)
        defer { try? FileManager.default.removeItem(at: f.tempDir) }

        let payload = try JSONEncoder().encode(["google": "AIza-test"])
        f.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false),
            KeychainReadOutcome(result: .authFailed(status: errSecUserCanceled), requiredUserInteraction: true)
        ])
        let article = try XCTUnwrap(f.appState.articles.first)
        let firstAttempt = await f.appState.translateFocusUnitWithAI(articleId: article.id, focusIndex: 0)
        XCTAssertNil(firstAttempt)
        XCTAssertEqual(f.appState.keychainDeniedFallbackContext, .postUpdateAuth)

        // Dismiss via "先略過，離線閱讀" (same handler as backdrop click & Esc).
        f.appState.dismissKeychainDeniedFallbackModal()
        XCTAssertNil(f.appState.keychainDeniedFallbackContext)
        XCTAssertTrue(f.service.aiOrchestrator.isKeyReadFailureCoolingDown(for: .google))

        // Inside 30s cooldown: triggering AI lookup stays offline without re-prompting.
        let readsDuringCooldown = f.backend.readCallCount
        clock.advance(by: 10)
        let secondAttempt = await f.appState.translateFocusUnitWithAI(articleId: article.id, focusIndex: 0)
        XCTAssertNil(secondAttempt)
        XCTAssertEqual(f.backend.readCallCount, readsDuringCooldown)
        XCTAssertNil(f.appState.keychainDeniedFallbackContext)

        // Offline lookup & reading continue working throughout.
        XCTAssertEqual(f.appState.articles.count, 1)

        // After 30s cooldown expires: next AI lookup re-triggers Keychain auth and succeeds when Always Allow is chosen.
        clock.advance(by: AIQueueOrchestrator.keyReadFailureCooldownSeconds + 1)
        f.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: false)
        ])
        let recovered = await f.appState.translateFocusUnitWithAI(articleId: article.id, focusIndex: 0)
        XCTAssertNotNil(recovered)
        XCTAssertEqual(f.prefsStore.authorizedKeychainAppVersion, "2.0.0")
        XCTAssertEqual(f.transport.requestCount, 1)
    }

    // MARK: - #202-1 Locked Keychain Connection Status

    func testLockedKeychainOnlyShowsConnectedForQueuedOrConfiguredCustomProviders() throws {
        let f = try makeFixture(
            mode: .keychain,
            authorizedVersion: "1.9.0",
            currentVersion: "2.0.0",
            seedKeychain: [.google: "AIza-test"]
        )
        defer { try? FileManager.default.removeItem(at: f.tempDir) }

        f.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false)
        ])

        // Initially only .google is in textModels.
        XCTAssertEqual(f.appState.providerConnectionStatus(for: .google), .connected)
        XCTAssertEqual(f.appState.providerConnectionStatus(for: .openai), .unconfigured)
        XCTAssertEqual(f.appState.providerConnectionStatus(for: .anthropic), .unconfigured)
        XCTAssertEqual(f.appState.providerConnectionStatus(for: .openrouter), .unconfigured)
        XCTAssertEqual(f.appState.providerConnectionStatus(for: .openaiCompatible), .unconfigured)

        // Adding an .anthropic model to decisionModels shows .anthropic as connected.
        var updated = f.appState.aiSettings
        updated.decisionModels = [AIModelConfig(provider: .anthropic, modelId: "claude-haiku-4-5")]
        f.appState.saveAISettings(updated)
        XCTAssertEqual(f.appState.providerConnectionStatus(for: .anthropic), .connected)
        XCTAssertEqual(f.appState.providerConnectionStatus(for: .openai), .unconfigured)

        // Explicitly enabling custom OpenAI-compatible endpoint with non-empty URL shows .connected.
        updated.customOpenAIEnabled = true
        updated.customOpenAIBaseURL = "http://localhost:11434/v1"
        f.appState.saveAISettings(updated)
        XCTAssertEqual(f.appState.providerConnectionStatus(for: .openaiCompatible), .connected)

        // Rendering provider statuses must never read or prompt Keychain.
        XCTAssertEqual(f.backend.readCallCount, 0)
    }

    // MARK: - #202-2 Reset API Key Notice Dismissal via Test Connection

    func testDiscoverAIModelsDismissesResetAPIKeyNoticeAfterRecoveringCorruptedLocalFile() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("phase755-reset-discover-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("api-keys.enc")
        try Data("corrupted".utf8).write(to: fileURL, options: .atomic)

        let backend = ScriptedKeychainBackend()
        let localStore = LocalEncryptedAPIKeyStore(
            fileURL: fileURL,
            deviceIdentity: StaticDeviceIdentity(uuid: "test-mac", username: "tester")
        )
        let prefsStore = InMemoryAPIKeyStoragePreferencesStore(
            storageMode: .localEncryptedFile,
            authorizedKeychainAppVersion: nil
        )
        let dualStore = DualModeAPIKeyStore(
            keychainStore: KeychainAPIKeyStore(backend: backend),
            localFileStore: localStore,
            preferencesStore: prefsStore,
            currentAppVersion: "2.0.0"
        )
        let transport = StubAITransport()
        let service = try ReadingService(
            userDBPath: tempDir.appendingPathComponent("user.sqlite").path,
            aiTransport: transport,
            apiKeyStore: dualStore
        )
        let appState = AppState(service: service, apiKeyStorageStore: dualStore)

        XCTAssertTrue(appState.sidebarNotices.items.contains(where: { $0.id == AppState.resetAPIKeyNoticeId }))

        let model = AIProviderConfigSheetModel(
            appState: appState,
            initialProvider: .google,
            initialTargetQueue: .text
        )
        model.apiKeyDraft = "AIza-recovered-via-test"
        await model.fetchModels(isAuto: false)

        XCTAssertTrue(model.hasFetchedOnce)
        XCTAssertEqual(try service.apiKey(for: .google), "AIza-recovered-via-test")
        XCTAssertFalse(appState.sidebarNotices.items.contains(where: { $0.id == AppState.resetAPIKeyNoticeId }))
    }

    // MARK: - #202-3 Fresh Install Save / Update Syncs Authorized Version

    func testFreshInstallSaveOrUpdateKeyMarksCurrentVersionAuthorizedAndRelaunchDoesNotShowGuide() async throws {
        let f = try makeFixture(
            mode: .keychain,
            authorizedVersion: nil,
            currentVersion: "2.0.0",
            seedKeychain: nil
        )
        defer { try? FileManager.default.removeItem(at: f.tempDir) }

        // 1. Fresh save in Settings marks current app version as authorized.
        f.appState.saveAPIKey("AIza-fresh-save", for: .google)
        XCTAssertEqual(f.prefsStore.authorizedKeychainAppVersion, "2.0.0")

        // 2. Updating key via test-connection discovery also keeps current app version authorized.
        f.prefsStore.authorizedKeychainAppVersion = nil
        _ = try await f.appState.discoverAIModels(provider: .google, apiKeyDraft: "AIza-fresh-discovered")
        XCTAssertEqual(f.prefsStore.authorizedKeychainAppVersion, "2.0.0")

        // 3. Simulate cold relaunch (new KeychainAPIKeyStore with empty memory cache, same backend & prefsStore).
        f.backend.defaultReadRequiresInteraction = false
        f.backend.readCallCount = 0
        let relaunchedDualStore = DualModeAPIKeyStore(
            keychainStore: KeychainAPIKeyStore(backend: f.backend),
            localFileStore: f.localStore,
            preferencesStore: f.prefsStore,
            currentAppVersion: "2.0.0"
        )
        let relaunchedService = try ReadingService(
            userDBPath: f.tempDir.appendingPathComponent("user.sqlite").path,
            aiTransport: f.transport,
            apiKeyStore: relaunchedDualStore
        )
        let relaunchedAppState = AppState(service: relaunchedService, apiKeyStorageStore: relaunchedDualStore)
        relaunchedAppState.preKeychainPromptYieldNanoseconds = 0
        relaunchedAppState.postCheck1SettleNanoseconds = 0

        let recorder = ReadAttemptRecorder()
        recorder.attach(to: f.backend, observing: relaunchedAppState)

        let article = try XCTUnwrap(relaunchedAppState.articles.first)
        let translated = await relaunchedAppState.translateFocusUnitWithAI(articleId: article.id, focusIndex: 0)
        XCTAssertNotNil(translated)
        XCTAssertEqual(f.backend.readAllowInteractionFlags, [false])
        XCTAssertEqual(recorder.snapshot().map(\.guideState), [.hidden])
        XCTAssertEqual(relaunchedAppState.keychainSyncGuideState, .hidden)
    }

    // MARK: - #202-4 Twice Single Allow Clears Memory Cache

    func testTwiceSingleAllowClearsKeychainCacheAndRePromptsAfter30SecondCooldown() async throws {
        let clock = MutableClock(Date(timeIntervalSince1970: 1_765_000_000))
        let f = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0", clock: clock)
        defer { try? FileManager.default.removeItem(at: f.tempDir) }

        let payload = try JSONEncoder().encode(["google": "AIza-test"])
        // First attempt: silent probe locked -> Check 1 Allow -> Check 2 silent probe fails -> immediately opens fallback.
        f.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true),
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false)
        ])

        let article = try XCTUnwrap(f.appState.articles.first)
        let first = await f.appState.translateFocusUnitWithAI(articleId: article.id, focusIndex: 0)
        XCTAssertNil(first)
        XCTAssertEqual(f.appState.keychainDeniedFallbackContext, .postUpdateAuth)
        XCTAssertFalse(
            f.appState.dualAPIKeyStore.keychainStore.hasLoadedMemoryCache,
            "Memory cache must be cleared after failing to obtain Always Allow"
        )
        XCTAssertEqual(f.transport.requestCount, 0)

        f.appState.dismissKeychainDeniedFallbackModal()
        XCTAssertTrue(f.service.aiOrchestrator.isKeyReadFailureCoolingDown(for: .google))

        // Inside 30s cooldown: stays offline without touching Keychain or network.
        let readsBeforeCooldownWait = f.backend.readCallCount
        clock.advance(by: 15)
        let blocked = await f.appState.translateFocusUnitWithAI(articleId: article.id, focusIndex: 0)
        XCTAssertNil(blocked)
        XCTAssertEqual(f.backend.readCallCount, readsBeforeCooldownWait)
        XCTAssertEqual(f.transport.requestCount, 0)

        // After 30s cooldown expires: re-triggers silent probe + sync guide + prompt and recovers on Always Allow.
        clock.advance(by: AIQueueOrchestrator.keyReadFailureCooldownSeconds + 1)
        let recorder = ReadAttemptRecorder()
        recorder.attach(to: f.backend, observing: f.appState)
        f.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: false)
        ])

        let recovered = await f.appState.translateFocusUnitWithAI(articleId: article.id, focusIndex: 0)
        XCTAssertNotNil(recovered)
        XCTAssertEqual(f.transport.requestCount, 1)
        let observed = recorder.snapshot()
        XCTAssertEqual(observed.map(\.allowUI), [false, true, false])
        XCTAssertEqual(observed[0].guideState, .hidden)
        XCTAssertEqual(observed[1].guideState, .authorizing(attempt: 1))
        XCTAssertEqual(f.prefsStore.authorizedKeychainAppVersion, "2.0.0")
    }

    // MARK: - #203-1 Silent Probe Detection

    func testSameVersionResignOrResetACLDetectedBySilentProbeShowsGuideBeforePrompt() async throws {
        let f = try makeFixture(mode: .keychain, authorizedVersion: "2.0.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f.tempDir) }

        let payload = try JSONEncoder().encode(["google": "AIza-test"])
        f.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: false)
        ])

        let recorder = ReadAttemptRecorder()
        recorder.attach(to: f.backend, observing: f.appState)

        let article = try XCTUnwrap(f.appState.articles.first)
        let translated = await f.appState.translateFocusUnitWithAI(articleId: article.id, focusIndex: 0)
        XCTAssertNotNil(translated)
        let observed = recorder.snapshot()
        XCTAssertEqual(observed.count, 3)
        XCTAssertEqual(observed[0].allowUI, false)
        XCTAssertEqual(observed[0].guideState, .hidden, "Silent probe must not flash guide before knowing interaction is required")
        XCTAssertEqual(observed[1].allowUI, true)
        XCTAssertEqual(observed[1].guideState, .authorizing(attempt: 1), "Guide must appear before interactive prompt")
        XCTAssertEqual(observed[2].allowUI, false)
        XCTAssertEqual(observed[2].guideState, .authorizing(attempt: 2))
        XCTAssertEqual(f.appState.keychainSyncGuideState, .hidden)
    }

    func testPermanentlyAllowedKeychainLoadsSilentlyWithoutShowingGuide() async throws {
        let f = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f.tempDir) }

        let payload = try JSONEncoder().encode(["google": "AIza-test"])
        f.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: false)
        ])

        let recorder = ReadAttemptRecorder()
        recorder.attach(to: f.backend, observing: f.appState)

        let article = try XCTUnwrap(f.appState.articles.first)
        let translated = await f.appState.translateFocusUnitWithAI(articleId: article.id, focusIndex: 0)
        XCTAssertNotNil(translated)
        XCTAssertEqual(f.backend.readAllowInteractionFlags, [false])
        XCTAssertEqual(recorder.snapshot().map(\.guideState), [.hidden])
        XCTAssertEqual(f.prefsStore.authorizedKeychainAppVersion, "2.0.0")
        XCTAssertEqual(f.appState.keychainSyncGuideState, .hidden)
    }

    // MARK: - #203-2 Full-Window Horizontal Centering

    func testKeychainSyncGuideCentersAcrossFullWindowRegardlessOfSidebarState() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)

        func measureGuideTipMidX(sidebarCollapsed: Bool) throws -> CGFloat {
            let f = try makeFixture(mode: .keychain)
            defer { try? FileManager.default.removeItem(at: f.tempDir) }
            f.appState.sidebarCollapsed = sidebarCollapsed
            f.appState.keychainSyncGuideState = .authorizing(attempt: 1)

            let windowSize = NSSize(width: 1220, height: 820)
            let window = NSWindow(
                contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: windowSize),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            var captured: CGRect = .zero
            let rootView = RootShellView(appState: f.appState)
                .frame(width: windowSize.width, height: windowSize.height)
                .onPreferenceChange(KeychainSyncGuideContentFramePreferenceKey.self) { frame in
                    if frame != .zero {
                        captured = frame
                    }
                }
            let hosting = NSHostingView(rootView: rootView)
            hosting.frame = NSRect(origin: .zero, size: windowSize)
            window.contentView = hosting
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            hosting.layoutSubtreeIfNeeded()

            XCTAssertGreaterThan(captured.width, 0, "Expected KeychainSyncGuideContentFramePreferenceKey to capture content frame (sidebarCollapsed=\(sidebarCollapsed))")
            return captured.midX
        }

        let expandedMidX = try measureGuideTipMidX(sidebarCollapsed: false)
        let collapsedMidX = try measureGuideTipMidX(sidebarCollapsed: true)

        XCTAssertEqual(expandedMidX, 610, accuracy: 2.0, "Guide must be centered across the full 1220px window even when sidebar is expanded")
        XCTAssertEqual(collapsedMidX, 610, accuracy: 2.0, "Guide must be centered across the full 1220px window when sidebar is collapsed")
        XCTAssertEqual(expandedMidX, collapsedMidX, accuracy: 1.0, "Guide horizontal center must not shift when toggling sidebar")
    }

    // MARK: - #207 Two-Check Settle Wait Cancellation Cleanup

    private final class ControllableSleep: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Void, any Error>?
        private var resumed = false

        func wait() async throws {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, any Error>) in
                    let shouldCancel: Bool = lock.withLock {
                        if Task.isCancelled {
                            return true
                        }
                        if resumed {
                            cont.resume()
                            return false
                        }
                        continuation = cont
                        return false
                    }
                    if shouldCancel {
                        cont.resume(throwing: CancellationError())
                    }
                }
            } onCancel: {
                let pending = lock.withLock { () -> CheckedContinuation<Void, any Error>? in
                    let cont = continuation
                    continuation = nil
                    return cont
                }
                pending?.resume(throwing: CancellationError())
            }
        }

        func resume() {
            let pending = lock.withLock { () -> CheckedContinuation<Void, any Error>? in
                resumed = true
                let cont = continuation
                continuation = nil
                return cont
            }
            pending?.resume()
        }
    }

    func testCancellingCallerTaskDuringNonZeroSettleWaitCleansUpGuideTaskCacheAndVersionMarker() async throws {
        let f = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f.tempDir) }

        let payload = try JSONEncoder().encode(["google": "AIza-test"])
        f.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: false)
        ])

        let (sleepEnteredStream, sleepEnteredContinuation) = AsyncStream<UInt64>.makeStream()
        defer { sleepEnteredContinuation.finish() }
        f.appState.postCheck1SettleNanoseconds = 5_000_000_000
        f.appState.keychainAuthSleep = { nanos in
            sleepEnteredContinuation.yield(nanos)
            try await Task.sleep(nanoseconds: nanos)
        }

        let authTask = Task {
            await f.appState.performPostUpdateKeychainAuthorization()
        }

        var iterator = sleepEnteredStream.makeAsyncIterator()
        let sleptNanos = await iterator.next()
        XCTAssertEqual(sleptNanos, 5_000_000_000)
        XCTAssertEqual(f.appState.keychainSyncGuideState, .authorizing(attempt: 2))
        XCTAssertNotNil(f.appState.activeKeychainAuthTask)

        let cancelStart = CFAbsoluteTimeGetCurrent()
        authTask.cancel()
        let ok = await authTask.value
        let cancelElapsed = CFAbsoluteTimeGetCurrent() - cancelStart

        XCTAssertFalse(ok)
        XCTAssertLessThan(cancelElapsed, 2.0, "Cancelling during settle wait must abort promptly instead of sleeping the full 5s")
        XCTAssertEqual(f.appState.keychainSyncGuideState, .hidden)
        XCTAssertNil(f.appState.activeKeychainAuthTask)
        XCTAssertEqual(f.prefsStore.authorizedKeychainAppVersion, "1.9.0")
        XCTAssertFalse(f.appState.dualAPIKeyStore.keychainStore.hasLoadedMemoryCache)
        XCTAssertEqual(f.backend.readCallCount, 2, "Check 2 must not execute after cancellation during settle wait")
        XCTAssertNil(f.appState.keychainDeniedFallbackContext)

        // Subsequent authorization attempt must recover cleanly without stuck task or spurious cooldown.
        f.appState.postCheck1SettleNanoseconds = 0
        f.appState.keychainAuthSleep = { try await Task.sleep(nanoseconds: $0) }
        f.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: false)
        ])
        let recovered = await f.appState.performPostUpdateKeychainAuthorization()
        XCTAssertTrue(recovered)
        XCTAssertEqual(f.prefsStore.authorizedKeychainAppVersion, "2.0.0")
        XCTAssertEqual(f.appState.keychainSyncGuideState, .hidden)
        XCTAssertNil(f.appState.activeKeychainAuthTask)
    }

    func testCancellingActiveKeychainAuthTaskDirectlyDuringNonZeroSettleWaitCleansUpState() async throws {
        let f = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f.tempDir) }

        let payload = try JSONEncoder().encode(["google": "AIza-test"])
        f.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: false)
        ])

        let (sleepEnteredStream, sleepEnteredContinuation) = AsyncStream<UInt64>.makeStream()
        defer { sleepEnteredContinuation.finish() }
        f.appState.postCheck1SettleNanoseconds = 5_000_000_000
        f.appState.keychainAuthSleep = { nanos in
            sleepEnteredContinuation.yield(nanos)
            try await Task.sleep(nanoseconds: nanos)
        }

        let authTask = Task {
            await f.appState.performPostUpdateKeychainAuthorization()
        }

        var iterator = sleepEnteredStream.makeAsyncIterator()
        let sleptNanos = await iterator.next()
        XCTAssertEqual(sleptNanos, 5_000_000_000)
        XCTAssertEqual(f.appState.keychainSyncGuideState, .authorizing(attempt: 2))
        XCTAssertNotNil(f.appState.activeKeychainAuthTask)

        let cancelStart = CFAbsoluteTimeGetCurrent()
        f.appState.activeKeychainAuthTask?.cancel()
        let ok = await authTask.value
        let cancelElapsed = CFAbsoluteTimeGetCurrent() - cancelStart

        XCTAssertFalse(ok)
        XCTAssertLessThan(cancelElapsed, 2.0, "Directly cancelling activeKeychainAuthTask must abort settle wait promptly")
        XCTAssertEqual(f.appState.keychainSyncGuideState, .hidden)
        XCTAssertNil(f.appState.activeKeychainAuthTask)
        XCTAssertEqual(f.prefsStore.authorizedKeychainAppVersion, "1.9.0")
        XCTAssertFalse(f.appState.dualAPIKeyStore.keychainStore.hasLoadedMemoryCache)
        XCTAssertEqual(f.backend.readCallCount, 2)
        XCTAssertNil(f.appState.keychainDeniedFallbackContext)
    }

    func testCancellingOneCoalescedCallerDuringSettleWaitDoesNotAbortRemainingCaller() async throws {
        let f = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f.tempDir) }

        let payload = try JSONEncoder().encode(["google": "AIza-test"])
        f.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: false)
        ])

        let (sleepEnteredStream, sleepEnteredContinuation) = AsyncStream<UInt64>.makeStream()
        defer { sleepEnteredContinuation.finish() }
        let sleepControl = ControllableSleep()
        f.appState.postCheck1SettleNanoseconds = 5_000_000_000
        f.appState.keychainAuthSleep = { nanos in
            sleepEnteredContinuation.yield(nanos)
            try await sleepControl.wait()
        }

        let caller1 = Task {
            await f.appState.performPostUpdateKeychainAuthorization()
        }

        var iterator = sleepEnteredStream.makeAsyncIterator()
        let sleptNanos = await iterator.next()
        XCTAssertEqual(sleptNanos, 5_000_000_000)

        let caller2 = Task {
            await f.appState.performPostUpdateKeychainAuthorization()
        }
        // Let caller2 enter performPostUpdateKeychainAuthorization() on MainActor and attach to the active task.
        try await Task.sleep(nanoseconds: 20_000_000)

        caller1.cancel()
        sleepControl.resume()

        let ok2 = await caller2.value
        _ = await caller1.value
        XCTAssertTrue(ok2)
        XCTAssertEqual(f.appState.keychainSyncGuideState, .hidden)
        XCTAssertNil(f.appState.activeKeychainAuthTask)
        XCTAssertEqual(f.prefsStore.authorizedKeychainAppVersion, "2.0.0")
    }
}
