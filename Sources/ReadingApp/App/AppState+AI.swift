import Foundation
import ReadingCore

// MARK: - AI Settings, Queue, Translation, Word Sense, Proper Noun & Backfill Coordination (Phase 3-1)

public enum AIProviderConnectionStatus: Equatable, Sendable {
    case connected
    case unconfigured
    case authInvalid

    public var displayLabel: String {
        switch self {
        case .connected: return "已連線"
        case .unconfigured: return "未設定"
        case .authInvalid: return "金鑰無效（已暫停）"
        }
    }

    public var shortLabel: String {
        switch self {
        case .connected: return "已連線"
        case .unconfigured: return "未設定"
        case .authInvalid: return "金鑰無效"
        }
    }
}

public struct AIProviderModelSearchResult: Equatable, Sendable {
    public let directAddModelId: String?
    public let directAddAlreadyInQueue: Bool
    public let filteredModels: [AIDiscoveredModel]
    public let eligibleModelCount: Int
    public let hiddenDecisionOnlyCount: Int

    public init(
        directAddModelId: String?,
        directAddAlreadyInQueue: Bool,
        filteredModels: [AIDiscoveredModel],
        eligibleModelCount: Int? = nil,
        hiddenDecisionOnlyCount: Int = 0
    ) {
        self.directAddModelId = directAddModelId
        self.directAddAlreadyInQueue = directAddAlreadyInQueue
        self.filteredModels = filteredModels
        self.eligibleModelCount = eligibleModelCount ?? filteredModels.count
        self.hiddenDecisionOnlyCount = hiddenDecisionOnlyCount
    }
}

public enum AIProviderModelPickerHelper {
    public static func evaluate(
        query: String,
        discoveredModels: [AIDiscoveredModel],
        existingModels: [AIModelConfig],
        provider: AIProviderKind,
        targetQueue: AIModelQueueKind = .text
    ) -> AIProviderModelSearchResult {
        let queueEligible = discoveredModels.filter { $0.isEligible(for: targetQueue) }
        let hiddenDecisionCount = targetQueue == .text
            ? discoveredModels.filter(\.isDecisionOnly).count
            : 0

        let raw = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = raw.lowercased()
        let filtered: [AIDiscoveredModel]
        if lower.isEmpty {
            filtered = queueEligible
        } else {
            filtered = queueEligible.filter {
                $0.id.lowercased().contains(lower) || $0.displayName.lowercased().contains(lower)
            }
        }
        let exactInEligible = queueEligible.contains { $0.id.lowercased() == lower }
        let blockedAsDecisionOnlyForText = targetQueue == .text && (
            discoveredModels.contains { $0.id.lowercased() == lower && $0.isDecisionOnly }
                || (provider == .google && AIModelConfig.isGoogleDecisionModelId(raw))
        )
        let directId = (!raw.isEmpty && !exactInEligible && !blockedAsDecisionOnlyForText) ? raw : nil
        let alreadyInQueue = directId != nil && existingModels.contains {
            $0.provider == provider && $0.modelId.lowercased() == lower
        }
        return AIProviderModelSearchResult(
            directAddModelId: directId,
            directAddAlreadyInQueue: alreadyInQueue,
            filteredModels: filtered,
            eligibleModelCount: queueEligible.count,
            hiddenDecisionOnlyCount: hiddenDecisionCount
        )
    }

    public static func modelSubtitle(
        for model: AIDiscoveredModel,
        targetQueue: AIModelQueueKind
    ) -> String {
        let modeDesc: String
        if model.isDecisionOnly {
            modeDesc = model.capability.displayLabel
        } else if targetQueue == .decision {
            modeDesc = "通用文字模型（以 JSON 分類執行）"
        } else {
            modeDesc = model.capability.displayLabel
        }
        return "Context \(model.formattedContextWindow) · \(modeDesc)"
    }
}

/// State & auto-fetch coordinator for `AIProviderConfigSheet` (#116).
@MainActor
@Observable
public final class AIProviderConfigSheetModel {
    public let appState: AppState
    public let allowProviderSwitching: Bool

    public var selectedProvider: AIProviderKind
    public var targetQueue: AIModelQueueKind
    public var isProviderMenuOpen: Bool = false
    public var apiKeyDraft: String = ""
    public var customBaseURLDraft: String = ""
    public var searchQuery: String = ""
    public var isFetchingModels: Bool = false
    public var fetchErrorMessage: String? = nil
    public var discoveredModels: [AIDiscoveredModel] = []
    public var hasFetchedOnce: Bool = false

    private var activeFetchID: UUID? = nil

    public init(
        appState: AppState,
        initialProvider: AIProviderKind,
        initialTargetQueue: AIModelQueueKind,
        allowProviderSwitching: Bool = false
    ) {
        self.appState = appState
        self.allowProviderSwitching = allowProviderSwitching
        self.selectedProvider = initialProvider
        self.targetQueue = initialTargetQueue
        syncDraftsFromAppState()
    }

    public var searchResult: AIProviderModelSearchResult {
        AIProviderModelPickerHelper.evaluate(
            query: searchQuery,
            discoveredModels: discoveredModels,
            existingModels: appState.aiSettings.models(for: targetQueue),
            provider: selectedProvider,
            targetQueue: targetQueue
        )
    }

    public func loadInitialStateAndAutoFetchIfNeeded() async {
        if appState.dualAPIKeyStore.requiresDeferredInteractiveUnlock {
            let authorized = await appState.performPostUpdateKeychainAuthorization()
            guard authorized else {
                apiKeyDraft = ""
                customBaseURLDraft = appState.aiSettings.customOpenAIBaseURL
                return
            }
        }
        syncDraftsFromAppState()
        if appState.hasStoredCredentials(for: selectedProvider) {
            await fetchModels(isAuto: true)
        }
    }

    public func selectProvider(_ provider: AIProviderKind) async {
        isProviderMenuOpen = false
        guard provider != selectedProvider else { return }
        selectedProvider = provider
        activeFetchID = nil
        isFetchingModels = false
        fetchErrorMessage = nil
        discoveredModels = []
        hasFetchedOnce = false
        searchQuery = ""
        syncDraftsFromAppState()

        if appState.hasStoredCredentials(for: provider) {
            await fetchModels(isAuto: true)
        }
    }

    public func fetchModels(isAuto: Bool) async {
        let provider = selectedProvider
        let draftKey = apiKeyDraft
        let customURL = customBaseURLDraft
        let hasDraftCred = !draftKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || (provider.supportsCustomBaseURL && !customURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

        if isAuto && !hasDraftCred {
            return
        }

        let fetchID = UUID()
        activeFetchID = fetchID
        fetchErrorMessage = nil
        isFetchingModels = true

        defer {
            if activeFetchID == fetchID {
                isFetchingModels = false
            }
        }

        do {
            let models = try await appState.discoverAIModels(
                provider: provider,
                apiKeyDraft: draftKey,
                customBaseURL: provider.supportsCustomBaseURL ? customURL : nil
            )
            guard activeFetchID == fetchID, selectedProvider == provider else { return }
            discoveredModels = models
            hasFetchedOnce = true
            fetchErrorMessage = nil
            if !isAuto {
                appState.showSidebarToast(
                    badge: .success,
                    title: "AI 連線成功",
                    description: "已讀取 \(provider.displayName) 可用模型（\(searchResult.eligibleModelCount) 個）。",
                    duration: .short
                )
            }
        } catch is CancellationError {
            return
        } catch {
            guard activeFetchID == fetchID, selectedProvider == provider else { return }
            fetchErrorMessage = error.localizedDescription
        }
    }

    public func addModel(
        modelId: String,
        inputTokenLimit: Int?,
        capability: AIModelCapability? = nil
    ) {
        let cleaned = modelId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        let provider = selectedProvider
        let matchedDiscovered = discoveredModels.first(where: { $0.id.lowercased() == cleaned.lowercased() })
        let resolvedCapability = capability ?? matchedDiscovered?.capability
        let resolvedInputTokenLimit = inputTokenLimit ?? matchedDiscovered?.inputTokenLimit
        let config = AIModelConfig(
            provider: provider,
            modelId: cleaned,
            inputTokenLimit: resolvedInputTokenLimit,
            capability: resolvedCapability
        )
        if targetQueue == .text && (config.isGoogleNativeDecisionModel || resolvedCapability == .decisionOnly) {
            appState.showSidebarToast(
                badge: .warning,
                title: "請加入決策模型",
                description: "「\(cleaned)」為專用決策模型，請加入「決策模型」清單。",
                duration: .long
            )
            return
        }
        if !apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || provider.supportsCustomBaseURL {
            appState.saveProviderConfiguration(
                provider: provider,
                apiKey: apiKeyDraft,
                customBaseURL: provider.supportsCustomBaseURL ? customBaseURLDraft : nil
            )
        }
        appState.addModelToAIQueue(config, queue: targetQueue)
        searchQuery = ""
        appState.showSidebarToast(
            badge: .success,
            title: "已加入模型",
            description: "已加入「\(targetQueue.displayTitle)」：\(cleaned)。",
            duration: .short
        )
    }

    public func saveProviderConfiguration() {
        appState.saveProviderConfiguration(
            provider: selectedProvider,
            apiKey: apiKeyDraft,
            customBaseURL: selectedProvider.supportsCustomBaseURL ? customBaseURLDraft : nil
        )
        appState.showSidebarToast(
            badge: .success,
            title: "已更新 AI 設定",
            description: "已更新 \(selectedProvider.displayName) 設定。",
            duration: .short
        )
    }

    private func syncDraftsFromAppState() {
        apiKeyDraft = appState.apiKey(for: selectedProvider)
        customBaseURLDraft = appState.aiSettings.customOpenAIBaseURL
    }
}

extension AppState {
    public var currentAIDate: Date {
        service.aiOrchestrator.currentDate
    }

    public func saveAISettings(_ updated: AISettingsConfig) {
        aiSettings = updated
        try? service.saveAISettingsConfig(updated)
        aiRuntimeRevision += 1
        dataRevision += 1
    }

    public func providerConnectionStatus(for provider: AIProviderKind) -> AIProviderConnectionStatus {
        if service.isProviderAuthInvalid(provider) {
            return .authInvalid
        }
        return hasStoredCredentials(for: provider) ? .connected : .unconfigured
    }

    /// Returns true when the provider has a saved API key (or a configured custom OpenAI-compatible URL),
    /// regardless of whether the key was later flagged invalid, so the config sheet knows whether to auto-verify.
    public func hasStoredCredentials(for provider: AIProviderKind) -> Bool {
        let usedInQueues = aiSettings.textModels.contains(where: { $0.provider == provider })
            || aiSettings.decisionModels.contains(where: { $0.provider == provider })
        if dualAPIKeyStore.requiresDeferredInteractiveUnlock {
            if provider.supportsCustomBaseURL {
                let hasURL = !aiSettings.customOpenAIBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                return hasURL && (aiSettings.customOpenAIEnabled || usedInQueues)
            }
            return usedInQueues
        }
        let hasKey = ((try? service.apiKey(for: provider)) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty == false
        if hasKey {
            return true
        }
        if provider.supportsCustomBaseURL {
            let hasURL = !aiSettings.customOpenAIBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            return hasURL && (aiSettings.customOpenAIEnabled || usedInQueues)
        }
        return false
    }

    public func saveProviderConfiguration(
        provider: AIProviderKind,
        apiKey: String?,
        customBaseURL: String? = nil
    ) {
        saveAPIKey(apiKey, for: provider)
        if provider.supportsCustomBaseURL {
            var updated = aiSettings
            let cleanedURL = (customBaseURL ?? updated.customOpenAIBaseURL)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            updated.customOpenAIBaseURL = cleanedURL.isEmpty ? provider.defaultBaseURL : cleanedURL
            let cleanedKey = (apiKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            updated.customOpenAIEnabled = !cleanedURL.isEmpty || !cleanedKey.isEmpty
            saveAISettings(updated)
        }
    }

    private func handleAPIKeyStorageReadError(_ error: APIKeyStorageError) {
        switch error {
        case .localFileDecryptionFailed:
            presentResetAPIKeyNotice()
        case .keychainAccessDenied, .keychainAuthNotPermanent:
            break
        case .keychainUnavailable, .localFileIOFailed:
            showSidebarToast(
                badge: .error,
                title: "讀取金鑰失敗",
                description: error.localizedDescription,
                duration: .long
            )
        }
    }

    public func apiKey(for provider: AIProviderKind) -> String {
        if dualAPIKeyStore.requiresDeferredInteractiveUnlock {
            return ""
        }
        do {
            return try service.apiKey(for: provider) ?? ""
        } catch let error as APIKeyStorageError {
            handleAPIKeyStorageReadError(error)
            return ""
        } catch {
            showSidebarToast(
                badge: .error,
                title: "讀取金鑰失敗",
                description: error.localizedDescription,
                duration: .long
            )
            return ""
        }
    }

    private func handleSuccessfulAPIKeyWrite(_ key: String?, for provider: AIProviderKind) {
        reconcileInvalidAPIKeyNoticeAfterKeyUpdate(clearedProvider: provider)
        let cleaned = key?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !cleaned.isEmpty {
            dismissResetAPIKeyNotice()
            service.aiOrchestrator.clearKeyReadFailureCooldown()
        }
    }

    public func saveAPIKey(_ key: String?, for provider: AIProviderKind) {
        do {
            try service.setAPIKey(key, for: provider)
            handleSuccessfulAPIKeyWrite(key, for: provider)
            aiRuntimeRevision += 1
        } catch {
            showSidebarToast(
                badge: .error,
                title: "儲存金鑰失敗",
                description: error.localizedDescription,
                duration: .long
            )
        }
    }

    public func discoverAIModels(
        provider: AIProviderKind,
        apiKeyDraft: String,
        customBaseURL: String? = nil
    ) async throws -> [AIDiscoveredModel] {
        let effectiveBase = customBaseURL ?? aiSettings.customOpenAIBaseURL
        if provider.supportsCustomBaseURL {
            var updated = aiSettings
            updated.customOpenAIBaseURL = effectiveBase.trimmingCharacters(in: .whitespacesAndNewlines)
            saveAISettings(updated)
        }
        let models = try await service.discoverAIModels(
            provider: provider,
            apiKeyOverride: apiKeyDraft,
            customBaseURL: effectiveBase
        )
        // Persist key & clear any prior invalid-key pause or reset-API notice once verified by successful discovery.
        do {
            try service.setAPIKey(apiKeyDraft, for: provider)
            handleSuccessfulAPIKeyWrite(apiKeyDraft, for: provider)
        } catch {
            // Keep discovery results usable even if optional persistence fails.
        }
        if provider.supportsCustomBaseURL {
            var updated = aiSettings
            updated.customOpenAIEnabled = true
            saveAISettings(updated)
        } else {
            aiRuntimeRevision += 1
        }
        return models
    }

    private func mutateAIQueue(
        _ queue: AIModelQueueKind,
        _ mutate: (inout [AIModelConfig], inout AISettingsConfig) -> Bool
    ) {
        var updated = aiSettings
        var list = updated.models(for: queue)
        guard mutate(&list, &updated) else { return }
        updated.setModels(list, for: queue)
        saveAISettings(updated)
    }

    public func addModelToAIQueue(_ model: AIModelConfig, queue: AIModelQueueKind = .text) {
        if queue == .text && (model.isGoogleNativeDecisionModel || model.capability == .decisionOnly) {
            return
        }
        mutateAIQueue(queue) { list, updated in
            guard !list.contains(where: { $0.id == model.id }) else { return false }
            list.append(model)
            if model.provider.supportsCustomBaseURL {
                updated.customOpenAIEnabled = true
            }
            return true
        }
    }

    public func removeAIModel(at index: Int, queue: AIModelQueueKind = .text) {
        mutateAIQueue(queue) { list, _ in
            guard index >= 0 && index < list.count else { return false }
            list.remove(at: index)
            return true
        }
        if queue == .text && aiSettings.textModels.isEmpty {
            downgradeLockedTextSelectionIfNeeded()
        }
    }

    public func moveAIModel(from index: Int, by delta: Int, queue: AIModelQueueKind = .text) {
        mutateAIQueue(queue) { list, _ in
            let target = index + delta
            guard index >= 0 && index < list.count,
                  target >= 0 && target < list.count else { return false }
            list.swapAt(index, target)
            return true
        }
    }

    public func updateAIModelLimits(
        modelConfigId: String,
        queue: AIModelQueueKind = .text,
        rpmLimit: Int?,
        tpmLimit: Int?,
        rpdLimit: Int?
    ) {
        mutateAIQueue(queue) { list, _ in
            guard let idx = list.firstIndex(where: { $0.id == modelConfigId }) else { return false }
            list[idx].rpmLimit = rpmLimit.flatMap { $0 > 0 ? $0 : nil }
            list[idx].tpmLimit = tpmLimit.flatMap { $0 > 0 ? $0 : nil }
            list[idx].rpdLimit = rpdLimit.flatMap { $0 > 0 ? $0 : nil }
            return true
        }
    }

    private func downgradeAIOnlyPhraseIfNeeded(in sel: inout ReaderSelectionState) -> Bool {
        guard sel.matchedPhrase?.requiresPhraseDetectionToggle == true else { return false }
        if sel.mode == .phrase {
            manualExpandDebounceTask?.cancel()
            sel.mode = .word
            sel.activeSpan = sel.singleWordSpan
            sel.isManualExpandPending = false
        }
        sel.matchedPhrase = nil
        sel.matchedPhraseTokenIds = []
        sel.matchedPhraseBridgeTokenIds = []
        return true
    }

    private func downgradeLockedTextSelectionIfNeeded() {
        guard var sel = readerSelection else { return }
        var changed = false
        if !aiSettings.effectivePhraseDetectionEnabled {
            changed = downgradeAIOnlyPhraseIfNeeded(in: &sel) || changed
        }
        if sel.mode == .coreference && !aiSettings.effectiveCoreferenceEnabled {
            manualExpandDebounceTask?.cancel()
            sel.mode = .word
            sel.activeSpan = sel.singleWordSpan
            sel.isManualExpandPending = false
            sel.coreferenceResolution = nil
            sel.isCoreferenceLoading = false
            changed = true
        }
        if changed {
            readerSelection = sel
        }
    }

    public func setAIFeatureEnabled(_ enabled: Bool, for feature: AIFeatureKind) {
        var updated = aiSettings
        updated.setFeatureDesiredEnabled(enabled, for: feature)
        saveAISettings(updated)

        if !enabled {
            switch feature {
            case .phraseDetection:
                if var sel = readerSelection, downgradeAIOnlyPhraseIfNeeded(in: &sel) {
                    readerSelection = sel
                }
            case .coreference:
                if var sel = readerSelection, sel.mode == .coreference {
                    manualExpandDebounceTask?.cancel()
                    sel.mode = .word
                    sel.activeSpan = sel.singleWordSpan
                    sel.coreferenceResolution = nil
                    sel.isCoreferenceLoading = false
                    readerSelection = sel
                }
            case .translation, .lookupAndBackfill, .properNounDetection:
                break
            }
        }
    }

    public func setProperNounDetectionMode(_ mode: ProperNounDetectionMode) {
        setAIFeatureEnabled(mode != .disabled, for: .properNounDetection)
    }

    public func notifyInvalidAIProvidersIfNeeded(_ providers: [AIProviderKind], degradedToOffline: Bool = false) {
        guard !providers.isEmpty else { return }
        let hasActiveNotice = sidebarNotices.items.contains { $0.id == Self.invalidAPIKeyNoticeId }
        if !hasActiveNotice {
            activeInvalidAPIKeyProviders = []
        }
        for provider in providers where !activeInvalidAPIKeyProviders.contains(provider) {
            activeInvalidAPIKeyProviders.append(provider)
        }
        let names = activeInvalidAPIKeyProviders.map(\.displayName).joined(separator: "、")
        presentInvalidAPIKeyNotice(providerNames: names, degradedToOffline: degradedToOffline)
        aiRuntimeRevision += 1
    }

    private func reconcileInvalidAPIKeyNoticeAfterKeyUpdate(clearedProvider: AIProviderKind) {
        activeInvalidAPIKeyProviders.removeAll { $0 == clearedProvider }
        guard sidebarNotices.items.contains(where: { $0.id == Self.invalidAPIKeyNoticeId }) else { return }
        if activeInvalidAPIKeyProviders.isEmpty {
            dismissInvalidAPIKeyNotice()
        } else {
            let names = activeInvalidAPIKeyProviders.map(\.displayName).joined(separator: "、")
            presentInvalidAPIKeyNotice(
                providerNames: names,
                degradedToOffline: lastInvalidAPIKeyDegradedToOffline
            )
        }
    }

    func runAITask<T>(
        fallback: T,
        invalidProviders: (T) -> [AIProviderKind],
        operation: () async throws -> T
    ) async -> T {
        do {
            let value = try await operation()
            notifyInvalidAIProvidersIfNeeded(invalidProviders(value), degradedToOffline: false)
            aiRuntimeRevision += 1
            return value
        } catch let error as AIError {
            if case .noAvailableModel(let newlyInvalid) = error {
                notifyInvalidAIProvidersIfNeeded(newlyInvalid, degradedToOffline: true)
            }
            aiRuntimeRevision += 1
            return fallback
        } catch let error as APIKeyStorageError {
            handleAPIKeyStorageReadError(error)
            aiRuntimeRevision += 1
            return fallback
        } catch let error as ReadingCoreError {
            if case .ioError(let message) = error {
                showSidebarToast(
                    badge: .error,
                    title: "讀取金鑰失敗",
                    description: message,
                    duration: .long
                )
            }
            aiRuntimeRevision += 1
            return fallback
        } catch {
            aiRuntimeRevision += 1
            return fallback
        }
    }

    // MARK: - #61 Contextual Sentence Translation

    @discardableResult
    public func translateFocusUnitWithAI(
        articleId: String,
        focusIndex: Int,
        skipModelId: String? = nil,
        forceRefresh: Bool = false
    ) async -> SentenceTranslation? {
        let outcome = await runAITask(fallback: nil, invalidProviders: { $0?.newlyInvalidProviders ?? [] }) {
            try await service.translateFocusUnitWithAI(
                articleId: articleId,
                focusIndex: focusIndex,
                skipModelId: skipModelId,
                forceRefresh: forceRefresh
            )
        }
        return outcome?.translation
    }

    // MARK: - #62 Contextual Word Sense

    @discardableResult
    public func lookupContextualWordSenseWithAI(
        articleId: String,
        focusIndex: Int,
        surfaceForm: String,
        lemma: String,
        dictionaryDefinitions: [DictionaryDefinition]? = nil,
        isPhraseLookup: Bool? = nil,
        skipModelId: String? = nil,
        forceRefresh: Bool = false
    ) async -> ContextualWordSense? {
        let outcome = await runAITask(fallback: nil, invalidProviders: { $0?.newlyInvalidProviders ?? [] }) {
            try await service.lookupContextualWordSenseWithAI(
                articleId: articleId,
                focusIndex: focusIndex,
                surfaceForm: surfaceForm,
                lemma: lemma,
                dictionaryDefinitions: dictionaryDefinitions,
                isPhraseLookup: isPhraseLookup,
                skipModelId: skipModelId,
                forceRefresh: forceRefresh
            )
        }
        return outcome?.sense
    }

    // MARK: - #63 Proper Noun Detection & Focus-Arrival Auto-Collection

    @discardableResult
    public func detectArticleProperNounsIfNeeded(articleId: String) async -> [DetectedProperNoun] {
        let cachedFallback = (try? service.cachedProperNounDetections(articleId: articleId)) ?? []
        let outcome = await runAITask(fallback: nil, invalidProviders: { $0?.newlyInvalidProviders ?? [] }) {
            try await service.detectArticleProperNounsIfNeeded(articleId: articleId)
        }
        return outcome?.detected ?? cachedFallback
    }

    @discardableResult
    public func handleFocusArrivalProperNouns(articleId: String, focusIndex: Int) async -> [VocabEntry] {
        guard let newlyCollected = try? service.collectProperNounsOnFocusArrival(
            articleId: articleId,
            focusIndex: focusIndex
        ), !newlyCollected.isEmpty else {
            return []
        }
        reloadVocabState(includeTags: false, includeQuizSummary: false)

        var updatedEntries: [VocabEntry] = []
        for entry in newlyCollected {
            let explained = await runAITask(fallback: nil, invalidProviders: { $0?.newlyInvalidProviders ?? [] }) {
                try await service.generateProperNounExplanationWithAI(
                    articleId: articleId,
                    focusIndex: focusIndex,
                    lemma: entry.lemma,
                    displayForm: entry.displayForm
                )
            }
            updatedEntries.append(explained?.entry ?? entry)
        }
        reloadVocabState(includeTags: false, includeQuizSummary: false)
        return updatedEntries
    }

    // MARK: - #64 On-Demand Dictionary AI Backfill

    @discardableResult
    public func backfillDictionaryEntryWithAI(
        lemma: String,
        displayForm: String? = nil,
        contextSentence: String? = nil
    ) async -> Bool {
        let outcome = await runAITask(fallback: nil, invalidProviders: { $0?.newlyInvalidProviders ?? [] }) {
            try await service.backfillDictionaryEntryWithAI(
                lemma: lemma,
                displayForm: displayForm,
                contextSentence: contextSentence
            )
        }
        if outcome != nil {
            dataRevision += 1
            return true
        }
        return false
    }
}
