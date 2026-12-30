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
        return (appState, service, backend, localStore, prefsStore, transport, tempDir)
    }

    // MARK: - #199 Trigger Conditions & Theme Mapping

    func testPostUpdateGuideTriggersOnlyInKeychainModeWithUnverifiedVersionAndConfiguredKeys() throws {
        // 1. Unauthorized keychain mode with items -> triggers
        let f1 = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f1.tempDir) }
        XCTAssertTrue(f1.appState.shouldTriggerPostUpdateKeychainGuide())

        // 2. Already authorized for current version -> never triggers
        let f2 = try makeFixture(mode: .keychain, authorizedVersion: "2.0.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f2.tempDir) }
        XCTAssertFalse(f2.appState.shouldTriggerPostUpdateKeychainGuide())

        // 3. Local encrypted file mode -> never triggers
        let f3 = try makeFixture(mode: .localEncryptedFile, authorizedVersion: nil, currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f3.tempDir) }
        XCTAssertFalse(f3.appState.shouldTriggerPostUpdateKeychainGuide())

        // 4. Keychain mode with zero items -> never triggers
        let f4 = try makeFixture(mode: .keychain, authorizedVersion: nil, currentVersion: "2.0.0", seedKeychain: nil)
        defer { try? FileManager.default.removeItem(at: f4.tempDir) }
        XCTAssertFalse(f4.appState.shouldTriggerPostUpdateKeychainGuide())

        // 5. Keychain mode with items but all models disabled -> never triggers
        let f5 = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f5.tempDir) }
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
                    palette: palette,
                    sidebarVisibleWidth: 216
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
        // Check 1 required interaction; Check 2 + unconditional Silent Probe passed immediately without interaction -> Always Allow!
        f.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: false),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: false)
        ])

        let article = try XCTUnwrap(f.appState.articles.first)
        let translated = await f.appState.translateFocusUnitWithAI(articleId: article.id, focusIndex: 0)
        XCTAssertNotNil(translated)
        XCTAssertEqual(f.prefsStore.authorizedKeychainAppVersion, "2.0.0")
        XCTAssertEqual(f.appState.keychainSyncGuideState, .hidden)
        XCTAssertNil(f.appState.keychainDeniedFallbackContext)
        XCTAssertFalse(f.appState.shouldTriggerPostUpdateKeychainGuide())
    }

    func testTwoCheckSingleAllowThenAlwaysAllowKeepsGuideVisibleAndSucceedsOnSecondPrompt() async throws {
        let f = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f.tempDir) }

        let payload = try JSONEncoder().encode(["google": "AIza-test"])
        // Check 1 prompted (single Allow), Check 2 prompted again (Always Allow), Silent Probe passed silently!
        f.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: false)
        ])

        let ok = await f.appState.performPostUpdateKeychainAuthorization()
        XCTAssertTrue(ok)
        XCTAssertEqual(f.backend.readCallCount, 3)
        XCTAssertEqual(f.backend.readAllowInteractionFlags, [true, true, false])
        XCTAssertEqual(f.prefsStore.authorizedKeychainAppVersion, "2.0.0")
        XCTAssertEqual(f.appState.keychainSyncGuideState, .hidden)
        XCTAssertNil(f.appState.keychainDeniedFallbackContext)
    }

    func testDenyOrTwiceSingleAllowDismissesGuideAndOpensFallbackContextWithCooldown() async throws {
        // Case 1: Denied on first prompt
        let f1 = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f1.tempDir) }

        f1.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecUserCanceled), requiredUserInteraction: true)
        ])

        let ok1 = await f1.appState.performPostUpdateKeychainAuthorization()
        XCTAssertFalse(ok1)
        XCTAssertEqual(f1.appState.keychainSyncGuideState, .hidden)
        XCTAssertEqual(f1.appState.keychainDeniedFallbackContext, .postUpdateAuth)
        XCTAssertNil(f1.prefsStore.authorizedKeychainAppVersion == "2.0.0" ? "2.0.0" : nil)
        XCTAssertTrue(f1.service.aiOrchestrator.isKeyReadFailureCoolingDown(for: .google))

        // Case 2: Single "Allow" twice -> silent probe returns errSecInteractionNotAllowed
        let f2 = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f2.tempDir) }

        let payload = try JSONEncoder().encode(["google": "AIza-test"])
        f2.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true),
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false)
        ])

        let ok2 = await f2.appState.performPostUpdateKeychainAuthorization()
        XCTAssertFalse(ok2)
        XCTAssertEqual(f2.appState.keychainSyncGuideState, .hidden)
        XCTAssertEqual(f2.appState.keychainDeniedFallbackContext, .postUpdateAuth)
        XCTAssertNotEqual(f2.prefsStore.authorizedKeychainAppVersion, "2.0.0")
        XCTAssertTrue(f2.service.aiOrchestrator.isKeyReadFailureCoolingDown(for: .google))

        // Case 3: Fast (< 350ms) Check 2 returning requiredUserInteraction: false still runs silent probe
        // and rejects false "Always Allow" when probe returns errSecInteractionNotAllowed.
        let f3 = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f3.tempDir) }
        f3.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: false),
            KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false)
        ])

        let ok3 = await f3.appState.performPostUpdateKeychainAuthorization()
        XCTAssertFalse(ok3)
        XCTAssertEqual(f3.backend.readAllowInteractionFlags, [true, true, false])
        XCTAssertEqual(f3.appState.keychainDeniedFallbackContext, .postUpdateAuth)
        XCTAssertNotEqual(f3.prefsStore.authorizedKeychainAppVersion, "2.0.0")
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
            KeychainReadOutcome(result: .authFailed(status: errSecUserCanceled), requiredUserInteraction: true)
        ])
        let okInitial = await fA.appState.performPostUpdateKeychainAuthorization()
        XCTAssertFalse(okInitial)
        XCTAssertEqual(fA.appState.keychainDeniedFallbackContext, .postUpdateAuth)
        XCTAssertTrue(fA.service.aiOrchestrator.isKeyReadFailureCoolingDown(for: .google))

        // Retry immediately (0s elapsed, still inside 30s cooldown) -> clears cooldown & succeeds!
        fA.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: false),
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
            KeychainReadOutcome(result: .authFailed(status: errSecUserCanceled), requiredUserInteraction: true)
        ])
        await fB.appState.switchAPIKeyStorageMode(to: .localEncryptedFile)
        XCTAssertEqual(fB.appState.keychainDeniedFallbackContext, .switchToLocalFile)
        XCTAssertEqual(fB.appState.apiKeyStorageMode, .keychain)
        XCTAssertTrue(fB.service.aiOrchestrator.isKeyReadFailureCoolingDown(for: .google))

        fB.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true)
        ])
        await fB.appState.retryKeychainAuthorizationFromFallbackModal()
        XCTAssertNil(fB.appState.keychainDeniedFallbackContext)
        XCTAssertEqual(fB.appState.apiKeyStorageMode, .localEncryptedFile)
        XCTAssertTrue(fB.backend.allAccounts().isEmpty)
        XCTAssertEqual(try fB.service.apiKey(for: .google), "AIza-test")
    }

    func testSkipMigrationSwitchesToEmptyLocalFileAndShowsRepasteToast() async throws {
        let f = try makeFixture(mode: .keychain, authorizedVersion: "1.9.0", currentVersion: "2.0.0")
        defer { try? FileManager.default.removeItem(at: f.tempDir) }

        f.backend.enqueueReadOutcomes([
            KeychainReadOutcome(result: .authFailed(status: errSecUserCanceled), requiredUserInteraction: true)
        ])
        await f.appState.switchAPIKeyStorageMode(to: .localEncryptedFile)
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
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: true),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: false),
            KeychainReadOutcome(result: .found(payload), requiredUserInteraction: false)
        ])
        let recovered = await f.appState.translateFocusUnitWithAI(articleId: article.id, focusIndex: 0)
        XCTAssertNotNil(recovered)
        XCTAssertEqual(f.prefsStore.authorizedKeychainAppVersion, "2.0.0")
        XCTAssertEqual(f.transport.requestCount, 1)
    }
}
