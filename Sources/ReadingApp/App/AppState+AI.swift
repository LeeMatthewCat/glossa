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
}

public struct AIProviderModelSearchResult: Equatable, Sendable {
    public let directAddModelId: String?
    public let directAddAlreadyInQueue: Bool
    public let filteredModels: [AIDiscoveredModel]

    public init(
        directAddModelId: String?,
        directAddAlreadyInQueue: Bool,
        filteredModels: [AIDiscoveredModel]
    ) {
        self.directAddModelId = directAddModelId
        self.directAddAlreadyInQueue = directAddAlreadyInQueue
        self.filteredModels = filteredModels
    }
}

public enum AIProviderModelPickerHelper {
    public static func evaluate(
        query: String,
        discoveredModels: [AIDiscoveredModel],
        existingModels: [AIModelConfig],
        provider: AIProviderKind
    ) -> AIProviderModelSearchResult {
        let raw = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = raw.lowercased()
        let filtered: [AIDiscoveredModel]
        if lower.isEmpty {
            filtered = discoveredModels
        } else {
            filtered = discoveredModels.filter {
                $0.id.lowercased().contains(lower) || $0.displayName.lowercased().contains(lower)
            }
        }
        let exactInDiscovered = discoveredModels.contains { $0.id.lowercased() == lower }
        let directId = (!raw.isEmpty && !exactInDiscovered) ? raw : nil
        let alreadyInQueue = directId != nil && existingModels.contains {
            $0.provider == provider && $0.modelId.lowercased() == lower
        }
        return AIProviderModelSearchResult(
            directAddModelId: directId,
            directAddAlreadyInQueue: alreadyInQueue,
            filteredModels: filtered
        )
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
        let hasKey = ((try? service.apiKey(for: provider)) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty == false
        if hasKey {
            return .connected
        }
        if provider.supportsCustomBaseURL {
            let hasURL = !aiSettings.customOpenAIBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let usedInQueues = aiSettings.textModels.contains(where: { $0.provider == provider })
                || aiSettings.decisionModels.contains(where: { $0.provider == provider })
            if hasURL && (aiSettings.customOpenAIEnabled || usedInQueues) {
                return .connected
            }
        }
        return .unconfigured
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

    public func apiKey(for provider: AIProviderKind) -> String {
        do {
            return try service.apiKey(for: provider) ?? ""
        } catch {
            showToast("讀取金鑰失敗：\(error.localizedDescription)")
            return ""
        }
    }

    public func saveAPIKey(_ key: String?, for provider: AIProviderKind) {
        do {
            try service.setAPIKey(key, for: provider)
            aiRuntimeRevision += 1
        } catch {
            showToast("儲存金鑰失敗：\(error.localizedDescription)")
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
        // Persist key & clear any prior invalid-key pause once verified by successful discovery.
        try? service.setAPIKey(apiKeyDraft, for: provider)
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

    private func downgradeLockedTextSelectionIfNeeded() {
        guard var sel = readerSelection else { return }
        if (sel.mode == .phrase && !aiSettings.effectivePhraseDetectionEnabled)
            || (sel.mode == .coreference && !aiSettings.effectiveCoreferenceEnabled) {
            manualExpandDebounceTask?.cancel()
            sel.mode = .word
            sel.activeSpan = sel.singleWordSpan
            sel.isManualExpandPending = false
            sel.coreferenceResolution = nil
            sel.isCoreferenceLoading = false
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
                if var sel = readerSelection, sel.mode == .phrase {
                    manualExpandDebounceTask?.cancel()
                    sel.mode = .word
                    sel.activeSpan = sel.singleWordSpan
                    sel.isManualExpandPending = false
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
        let names = providers.map(\.displayName).joined(separator: "、")
        if degradedToOffline {
            showToast("\(names) 金鑰無效，已暫停呼叫並切換為離線模式，請至設定頁更新")
        } else {
            showToast("\(names) 金鑰無效，已暫停呼叫並自動切換至下一供應商")
        }
        aiRuntimeRevision += 1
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
        } catch let error as ReadingCoreError {
            if case .ioError(let message) = error {
                showToast("讀取金鑰失敗：\(message)")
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
        skipModelId: String? = nil,
        forceRefresh: Bool = false
    ) async -> ContextualWordSense? {
        let outcome = await runAITask(fallback: nil, invalidProviders: { $0?.newlyInvalidProviders ?? [] }) {
            try await service.lookupContextualWordSenseWithAI(
                articleId: articleId,
                focusIndex: focusIndex,
                surfaceForm: surfaceForm,
                lemma: lemma,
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
