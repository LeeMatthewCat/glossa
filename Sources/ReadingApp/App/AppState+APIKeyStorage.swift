import Foundation
import ReadingCore
import Security

// MARK: - Phase 7-5.5 State Models (ADR-0020)

public enum KeychainSyncGuideStyle: Equatable, Sendable {
    case light
    case dark

    /// Maps Glossa's 3 reading themes to the prototype's Light/Dark Keychain guide variants:
    /// `.paper` & `.light` -> `.light` (`#keychainGuideLight`); `.dark` -> `.dark` (`#keychainGuideDark`).
    public static func resolve(for theme: AppTheme) -> KeychainSyncGuideStyle {
        switch theme {
        case .paper, .light: return .light
        case .dark: return .dark
        }
    }
}

public enum KeychainSyncGuideState: Equatable, Sendable {
    case hidden
    case authorizing(attempt: Int)

    public var isVisible: Bool {
        if case .authorizing = self { return true }
        return false
    }
}

public enum KeychainDeniedFallbackContext: Equatable, Sendable {
    case postUpdateAuth
    case switchToLocalFile
}

/// Reference-counted waiter bridge for coalesced post-update Keychain authorization callers.
/// Cancelling one caller only cancels the underlying shared task once no active non-cancelled
/// waiters remain.
internal final class KeychainAuthWaiterBox: @unchecked Sendable {
    final class Lease: @unchecked Sendable {
        private let lock = NSLock()
        private let box: KeychainAuthWaiterBox
        private var released = false

        fileprivate init(box: KeychainAuthWaiterBox) {
            self.box = box
        }

        func release(cancelled: Bool) {
            let shouldCancelTask: Bool = lock.withLock {
                guard !released else { return false }
                released = true
                return box.releaseWaiter(cancelled: cancelled)
            }
            if shouldCancelTask {
                box.task.cancel()
            }
        }
    }

    let task: Task<Bool, Never>
    private let lock = NSLock()
    private var activeWaiters = 0

    init(task: Task<Bool, Never>) {
        self.task = task
    }

    func acquireLease() -> Lease {
        lock.withLock {
            activeWaiters += 1
        }
        return Lease(box: self)
    }

    private func releaseWaiter(cancelled: Bool) -> Bool {
        lock.withLock {
            activeWaiters -= 1
            return cancelled && activeWaiters == 0
        }
    }
}

// MARK: - Post-Update Keychain Two-Check Authorization

extension AppState {
    private enum TwoCheckOutcome: Sendable {
        case permanentSuccess
        case noKeys
        case denied(APIKeyStorageError)
        case notPermanent
        case cancelled
    }

    /// True when at least one enabled AI model requires an API key.
    public var hasEnabledKeyRequiringAIModel: Bool {
        aiSettings.textModels.contains(where: { $0.isEnabled && $0.provider.requiresAPIKey })
            || aiSettings.decisionModels.contains(where: { $0.isEnabled && $0.provider.requiresAPIKey })
    }

    /// Checks whether the synchronized "Always Allow" guide should appear:
    /// only in `.keychain` mode, when at least one AI provider is enabled, Keychain metadata exists,
    /// memory cache has not been loaded yet, and a non-interactive silent probe reports that macOS
    /// requires interactive authorization (covers version updates, same-version re-signs, and ACL resets).
    public func shouldTriggerPostUpdateKeychainGuide() -> Bool {
        guard apiKeyStorageMode == .keychain else { return false }
        guard hasEnabledKeyRequiringAIModel else { return false }
        guard !dualAPIKeyStore.keychainStore.hasLoadedMemoryCache else { return false }
        guard dualAPIKeyStore.keychainStore.hasAnyItemMetadata() else { return false }
        return dualAPIKeyStore.keychainStore.probeRequiresInteractiveAuthorization()
    }

    private func allRelevantKeyProvidersCoolingDown() -> Bool {
        let configured = Set(
            (aiSettings.textModels + aiSettings.decisionModels)
                .map(\.provider)
                .filter(\.requiresAPIKey)
        )
        let targets = configured.isEmpty
            ? AIProviderKind.allCases.filter(\.requiresAPIKey)
            : Array(configured)
        return targets.allSatisfy { service.aiOrchestrator.isKeyReadFailureCoolingDown(for: $0) }
    }

    func performPostUpdateKeychainAuthorizationForUnlockHandler() async throws {
        let ok = await performPostUpdateKeychainAuthorization(bypassCooldown: false)
        if !ok {
            throw lastKeychainAuthError ?? APIKeyStorageError.keychainAccessDenied(status: errSecAuthFailed)
        }
    }

    private func awaitSharedKeychainAuth(_ box: KeychainAuthWaiterBox) async -> Bool {
        let lease = box.acquireLease()
        return await withTaskCancellationHandler {
            let result = await box.task.value
            lease.release(cancelled: false)
            return result
        } onCancel: {
            lease.release(cancelled: true)
        }
    }

    /// Runs the synchronized post-update Keychain guide and Two-Check verification off the main thread.
    /// Coalesces concurrent triggers so only one guide/prompt sequence runs at a time.
    @discardableResult
    public func performPostUpdateKeychainAuthorization(bypassCooldown: Bool = false) async -> Bool {
        if let existingBox = activeKeychainAuthWaiterBox {
            return await awaitSharedKeychainAuth(existingBox)
        }
        if let existing = activeKeychainAuthTask {
            return await existing.value
        }
        guard !Task.isCancelled else { return false }

        guard apiKeyStorageMode == .keychain else { return true }
        guard !dualAPIKeyStore.keychainStore.hasLoadedMemoryCache else { return true }
        guard dualAPIKeyStore.keychainStore.hasAnyItemMetadata() else { return true }
        if !bypassCooldown && allRelevantKeyProvidersCoolingDown() {
            return false
        }

        let keychainStore = dualAPIKeyStore.keychainStore
        let settleNanos = postCheck1SettleNanoseconds
        let sleep = keychainAuthSleep
        let taskID = UUID()

        let task = Task<Bool, Never> { @MainActor [weak self] in
            guard let self else { return false }
            defer {
                if self.activeKeychainAuthTaskID == taskID {
                    self.activeKeychainAuthTask = nil
                    self.activeKeychainAuthWaiterBox = nil
                    self.activeKeychainAuthTaskID = nil
                }
            }
            self.lastKeychainAuthError = nil

            // Phase 0: Silent non-interactive pre-check while guide remains hidden.
            let silentProbe = Task.detached(priority: .userInitiated) {
                keychainStore.probeSilentLoad()
            }
            let silentOutcome = await withTaskCancellationHandler {
                await silentProbe.value
            } onCancel: {
                silentProbe.cancel()
            }
            if Task.isCancelled {
                self.dualAPIKeyStore.invalidateCaches()
                return false
            }

            switch silentOutcome {
            case .loadedSilently:
                self.dualAPIKeyStore.preferencesStore.authorizedKeychainAppVersion = self.dualAPIKeyStore.currentAppVersion
                self.lastKeychainAuthError = nil
                self.service.aiOrchestrator.clearKeyReadFailureCooldown()
                self.aiRuntimeRevision += 1
                return true

            case .noKeys:
                self.lastKeychainAuthError = nil
                return true

            case .unavailable(let error):
                self.clearKeychainCachesAndRecordAuthFailure(error: error)
                return false

            case .requiresInteractiveAuth:
                break
            }

            // Phase 1: Show full-window dark scrim + bottom guide before opening the OS dialog.
            let outcome: TwoCheckOutcome = await self.runWithKeychainSyncGuide { [weak self] in
                if Task.isCancelled {
                    return .cancelled
                }

                // Check 1: loads consolidated item or auto-migrates legacy per-provider items.
                do {
                    let loaded = try keychainStore.loadAllKeysUncached(allowUserInteraction: true)
                    if loaded.keys.isEmpty && !keychainStore.hasConsolidatedItemMetadata() {
                        return .noKeys
                    }
                } catch let error as APIKeyStorageError {
                    keychainStore.invalidateCache()
                    return .denied(error)
                } catch {
                    keychainStore.invalidateCache()
                    return .denied(.keychainAccessDenied(status: errSecAuthFailed))
                }

                if Task.isCancelled {
                    keychainStore.invalidateCache()
                    return .cancelled
                }

                // Transition guide attempt while keeping scrim and bottom guide visible.
                await MainActor.run { [weak self] in
                    self?.keychainSyncGuideState = .authorizing(attempt: 2)
                }

                // Give macOS securityd a brief moment to commit the updated "Always Allow" ACL
                // from Check 1 before Check 2 silently verifies permanent authorization.
                if settleNanos > 0 {
                    do {
                        try await sleep(settleNanos)
                    } catch {
                        keychainStore.invalidateCache()
                        return .cancelled
                    }
                }
                if Task.isCancelled {
                    keychainStore.invalidateCache()
                    return .cancelled
                }

                // Check 2: non-interactive silent verification of whether Check 1 granted
                // "Always Allow". Using `allowUserInteraction: false` prevents macOS Login
                // Keychain from popping additional dialogs (2 per call on single "Allow")
                // and deterministically verifies the committed ACL.
                let check2 = keychainStore.readConsolidatedItemDirectly(allowUserInteraction: false)
                switch check2.result {
                case .found:
                    if Task.isCancelled {
                        keychainStore.invalidateCache()
                        return .cancelled
                    }
                    if !check2.requiredUserInteraction {
                        return .permanentSuccess
                    }
                    keychainStore.invalidateCache()
                    return .notPermanent
                case .authFailed:
                    keychainStore.invalidateCache()
                    return .notPermanent
                case .error(let status):
                    keychainStore.invalidateCache()
                    return .denied(.keychainUnavailable(status: status, detail: "第二次驗證讀取失敗"))
                case .notFound:
                    keychainStore.invalidateCache()
                    return .noKeys
                }
            }

            switch outcome {
            case .permanentSuccess:
                self.dualAPIKeyStore.preferencesStore.authorizedKeychainAppVersion = self.dualAPIKeyStore.currentAppVersion
                self.lastKeychainAuthError = nil
                self.service.aiOrchestrator.clearKeyReadFailureCooldown()
                self.aiRuntimeRevision += 1
                return true

            case .noKeys:
                self.lastKeychainAuthError = nil
                return true

            case .denied(let error):
                self.clearKeychainCachesAndRecordAuthFailure(error: error)
                return false

            case .notPermanent:
                self.clearKeychainCachesAndRecordAuthFailure(error: APIKeyStorageError.keychainAuthNotPermanent)
                return false

            case .cancelled:
                self.dualAPIKeyStore.invalidateCaches()
                self.service.aiOrchestrator.clearAPIKeyCache()
                return false
            }
        }

        let box = KeychainAuthWaiterBox(task: task)
        activeKeychainAuthTaskID = taskID
        activeKeychainAuthTask = task
        activeKeychainAuthWaiterBox = box
        return await awaitSharedKeychainAuth(box)
    }

    /// Displays the full-window Keychain sync guide, gives SwiftUI a brief redraw tick before
    /// macOS opens its password dialog, executes `operation` off the main thread, and always
    /// hides the guide on exit.
    private func runWithKeychainSyncGuide<ResultValue: Sendable>(
        initialAttempt: Int = 1,
        operation: @escaping @Sendable () async -> ResultValue
    ) async -> ResultValue {
        keychainSyncGuideState = .authorizing(attempt: initialAttempt)
        defer {
            keychainSyncGuideState = .hidden
        }

        let yieldNanos = preKeychainPromptYieldNanoseconds
        if yieldNanos > 0 {
            try? await keychainAuthSleep(yieldNanos)
        } else {
            await Task.yield()
        }

        let detached = Task.detached(priority: .userInitiated) {
            await operation()
        }
        return await withTaskCancellationHandler {
            await detached.value
        } onCancel: {
            detached.cancel()
        }
    }

    private func clearKeychainCachesAndRecordAuthFailure(error: APIKeyStorageError) {
        dualAPIKeyStore.invalidateCaches()
        service.aiOrchestrator.clearAPIKeyCache()
        if dualAPIKeyStore.isCurrentVersionKeychainAuthorized {
            dualAPIKeyStore.preferencesStore.authorizedKeychainAppVersion = nil
        }
        lastKeychainAuthError = error
        service.aiOrchestrator.recordKeyReadFailureCooldown(error: error)
        keychainDeniedFallbackContext = .postUpdateAuth
        aiRuntimeRevision += 1
    }

    // MARK: - Dual-Mode Switching & Single-Copy Migration (#200)

    /// Switches between macOS Keychain and the local encrypted file, migrating existing keys
    /// and strictly removing the old copy after the destination write succeeds.
    public func switchAPIKeyStorageMode(to target: APIKeyStorageMode) async {
        guard target != apiKeyStorageMode, !isSwitchingAPIKeyStorageMode else { return }
        isSwitchingAPIKeyStorageMode = true
        defer { isSwitchingAPIKeyStorageMode = false }

        let keychainStore = dualAPIKeyStore.keychainStore
        let localFileStore = dualAPIKeyStore.localFileStore

        switch target {
        case .keychain:
            let loadedKeys: [AIProviderKind: String]
            do {
                loadedKeys = try localFileStore.loadAllKeys()
            } catch APIKeyStorageError.localFileDecryptionFailed {
                try? localFileStore.deleteFile()
                applySwitchedStorageMode(.keychain, authorizedKeychainVersion: nil)
                dismissResetAPIKeyNotice()
                showSidebarToast(
                    badge: .success,
                    title: "API 已切換至鑰匙圈",
                    description: "已切換至 macOS 鑰匙圈，請至「AI 模型」重新設定金鑰。",
                    duration: .long
                )
                return
            } catch {
                showSidebarToast(
                    badge: .error,
                    title: "切換失敗",
                    description: error.localizedDescription,
                    duration: .long
                )
                return
            }

            if loadedKeys.isEmpty {
                // No keys configured: switch silently without touching macOS Keychain.
                try? localFileStore.deleteFile()
                applySwitchedStorageMode(.keychain, authorizedKeychainVersion: nil)
                dismissResetAPIKeyNotice()
                showSidebarToast(
                    badge: .success,
                    title: "API 已切換至鑰匙圈",
                    description: "已切換為 macOS 鑰匙圈，改由 macOS 系統權限把關。",
                    duration: .long
                )
                return
            }

            let writeError: (any Error)? = await Task.detached(priority: .userInitiated) {
                do {
                    try keychainStore.saveAllKeys(loadedKeys)
                    return nil
                } catch {
                    return error
                }
            }.value

            if let writeError {
                // Preserve `.localEncryptedFile` mode and intact encrypted file when canceled or failed.
                if case APIKeyStorageError.keychainAccessDenied = writeError {
                    return
                }
                showSidebarToast(
                    badge: .error,
                    title: "切換失敗",
                    description: writeError.localizedDescription,
                    duration: .long
                )
                return
            }

            // Strictly remove the old local encrypted file only after Keychain write succeeded.
            do {
                try localFileStore.deleteFile()
            } catch {
                try? await Task.detached(priority: .userInitiated) {
                    try keychainStore.deleteAllKeys()
                }.value
                showSidebarToast(
                    badge: .error,
                    title: "切換失敗",
                    description: "無法移除舊本機加密檔，已還原並維持原本模式。",
                    duration: .long
                )
                return
            }
            applySwitchedStorageMode(.keychain, authorizedKeychainVersion: dualAPIKeyStore.currentAppVersion)
            dismissResetAPIKeyNotice()
            showSidebarToast(
                badge: .success,
                title: "API 已切換至鑰匙圈",
                description: "已搬移既有金鑰並刪除本機加密檔，改由 macOS 系統權限把關。",
                duration: .long
            )

        case .localEncryptedFile:
            if !keychainStore.hasAnyItemMetadata() {
                // No keys configured in Keychain: switch silently without triggering a password dialog.
                applySwitchedStorageMode(.localEncryptedFile, authorizedKeychainVersion: nil)
                showSidebarToast(
                    badge: .success,
                    title: "API 已切換至加密檔",
                    description: "已切換為本機加密檔，日後更新不再詢問密碼。",
                    duration: .long
                )
                return
            }

            // Phase 0: Silent non-interactive pre-check while guide remains hidden.
            let silentOutcome = await Task.detached(priority: .userInitiated) {
                keychainStore.probeSilentLoad()
            }.value

            let keys: [AIProviderKind: String]
            switch silentOutcome {
            case .loadedSilently(let loaded):
                keys = loaded

            case .noKeys:
                keys = [:]

            case .unavailable(let error):
                showSidebarToast(
                    badge: .error,
                    title: "切換失敗",
                    description: error.localizedDescription,
                    duration: .long
                )
                return

            case .requiresInteractiveAuth:
                // Phase 1: Show full-window dark scrim + bottom guide before opening the OS dialog.
                let readResult: Result<[AIProviderKind: String], any Error> = await runWithKeychainSyncGuide {
                    do {
                        let loaded = try keychainStore.loadAllKeysUncached(allowUserInteraction: true)
                        return .success(loaded.keys)
                    } catch {
                        return .failure(error)
                    }
                }

                switch readResult {
                case .success(let loaded):
                    keys = loaded
                case .failure(let error):
                    if let storageError = error as? APIKeyStorageError,
                       case .keychainAccessDenied = storageError {
                        service.aiOrchestrator.recordKeyReadFailureCooldown(error: storageError)
                        keychainDeniedFallbackContext = .switchToLocalFile
                        return
                    }
                    showSidebarToast(
                        badge: .error,
                        title: "切換失敗",
                        description: error.localizedDescription,
                        duration: .long
                    )
                    return
                }
            }

            let writeError: (any Error)? = await Task.detached(priority: .userInitiated) {
                do {
                    if !keys.isEmpty {
                        try localFileStore.saveAllKeys(keys)
                    }
                    return nil
                } catch {
                    return error
                }
            }.value

            if let writeError {
                showSidebarToast(
                    badge: .error,
                    title: "切換失敗",
                    description: writeError.localizedDescription,
                    duration: .long
                )
                return
            }

            // Strictly remove old Keychain entries (consolidated + legacy) after encrypted file write succeeded.
            let deleteError: (any Error)? = await Task.detached(priority: .userInitiated) {
                do {
                    try keychainStore.deleteAllKeys()
                    return nil
                } catch {
                    return error
                }
            }.value

            if deleteError != nil {
                if !keys.isEmpty {
                    try? localFileStore.deleteFile()
                }
                showSidebarToast(
                    badge: .error,
                    title: "切換失敗",
                    description: "無法清除舊鑰匙圈紀錄，已還原並維持 macOS 鑰匙圈模式。",
                    duration: .long
                )
                return
            }

            applySwitchedStorageMode(.localEncryptedFile, authorizedKeychainVersion: nil)
            dismissResetAPIKeyNotice()
            showSidebarToast(
                badge: .success,
                title: "API 已切換至加密檔",
                description: "已搬移既有金鑰並清除舊鑰匙圈紀錄，日後更新不再詢問密碼。",
                duration: .long
            )
        }
    }

    func applySwitchedStorageMode(
        _ mode: APIKeyStorageMode,
        authorizedKeychainVersion: String?
    ) {
        dualAPIKeyStore.preferencesStore.storageMode = mode
        dualAPIKeyStore.preferencesStore.authorizedKeychainAppVersion = authorizedKeychainVersion
        apiKeyStorageMode = mode
        dualAPIKeyStore.invalidateCaches()
        service.aiOrchestrator.clearAPIKeyCache()
        aiRuntimeRevision += 1
    }

    /// Applies the initial storage mode selected during first-launch onboarding
    /// directly without triggering migration or interactive Keychain prompts.
    public func applyInitialOnboardingAPIKeyStorageMode(_ mode: APIKeyStorageMode) {
        if dualAPIKeyStore.currentMode != mode {
            dualAPIKeyStore.setModeDirectlyForInitialOnboarding(mode)
        }
        apiKeyStorageMode = mode
        service.aiOrchestrator.clearAPIKeyCache()
        aiRuntimeRevision += 1
    }

    // MARK: - Unified Denied Fallback Modal Actions (#201)

    /// Dismisses the unified fallback modal while keeping the existing 30-second
    /// key-read failure cooldown active (identical to backdrop click / `Esc` /「先略過，離線閱讀」).
    public func dismissKeychainDeniedFallbackModal() {
        keychainDeniedFallbackContext = nil
        if !allRelevantKeyProvidersCoolingDown() {
            let err = lastKeychainAuthError ?? APIKeyStorageError.keychainAccessDenied(status: errSecUserCanceled)
            service.aiOrchestrator.recordKeyReadFailureCooldown(error: err)
        }
        aiRuntimeRevision += 1
    }

    /// Immediately clears the 30-second key-read failure cooldown and retries Keychain authorization
    /// according to the modal entry context.
    public func retryKeychainAuthorizationFromFallbackModal() async {
        guard let context = keychainDeniedFallbackContext else { return }
        keychainDeniedFallbackContext = nil
        service.aiOrchestrator.clearKeyReadFailureCooldown()
        lastKeychainAuthError = nil

        switch context {
        case .postUpdateAuth:
            _ = await performPostUpdateKeychainAuthorization(bypassCooldown: true)
        case .switchToLocalFile:
            await switchAPIKeyStorageMode(to: .localEncryptedFile)
        }
    }

    /// Switches directly to the local encrypted file mode with an empty file, skipping migration
    /// when the Keychain remains locked (explicit single-valid-copy exception per ADR-0020).
    public func switchToLocalEncryptedFileSkippingMigrationFromFallbackModal() {
        keychainDeniedFallbackContext = nil
        lastKeychainAuthError = nil
        try? dualAPIKeyStore.localFileStore.saveAllKeys([:])
        applySwitchedStorageMode(.localEncryptedFile, authorizedKeychainVersion: nil)
        service.aiOrchestrator.clearKeyReadFailureCooldown()
        dismissResetAPIKeyNotice()
        showSidebarToast(
            badge: .success,
            title: "API 已切換至加密檔",
            description: "已略過搬移並啟用本機加密檔，請至「AI 模型」重貼金鑰，日後更新不再詢問密碼。",
            duration: .long
        )
    }
}
