import Foundation
import ReadingCore

// MARK: - AI Settings, Queue, Translation, Word Sense, Proper Noun & Backfill Coordination (Phase 3-1)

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
        if provider.supportsCustomBaseURL && effectiveBase != aiSettings.customOpenAIBaseURL {
            var updated = aiSettings
            updated.customOpenAIBaseURL = effectiveBase
            saveAISettings(updated)
        }
        let models = try await service.discoverAIModels(
            provider: provider,
            apiKeyOverride: apiKeyDraft,
            customBaseURL: effectiveBase
        )
        // Persist key & clear any prior invalid-key pause once verified by successful discovery.
        try? service.setAPIKey(apiKeyDraft, for: provider)
        aiRuntimeRevision += 1
        return models
    }

    public func addModelToAIQueue(_ model: AIModelConfig) {
        var updated = aiSettings
        if !updated.queue.contains(where: { $0.id == model.id }) {
            updated.queue.append(model)
            saveAISettings(updated)
        }
    }

    public func removeAIModel(at index: Int) {
        guard index >= 0 && index < aiSettings.queue.count else { return }
        var updated = aiSettings
        updated.queue.remove(at: index)
        saveAISettings(updated)
    }

    public func moveAIModel(from index: Int, by delta: Int) {
        let target = index + delta
        guard index >= 0 && index < aiSettings.queue.count,
              target >= 0 && target < aiSettings.queue.count else { return }
        var updated = aiSettings
        updated.queue.swapAt(index, target)
        saveAISettings(updated)
    }

    public func updateAIModelLimits(
        modelConfigId: String,
        rpmLimit: Int?,
        tpmLimit: Int?,
        rpdLimit: Int?
    ) {
        guard let idx = aiSettings.queue.firstIndex(where: { $0.id == modelConfigId }) else { return }
        var updated = aiSettings
        updated.queue[idx].rpmLimit = rpmLimit.flatMap { $0 > 0 ? $0 : nil }
        updated.queue[idx].tpmLimit = tpmLimit.flatMap { $0 > 0 ? $0 : nil }
        updated.queue[idx].rpdLimit = rpdLimit.flatMap { $0 > 0 ? $0 : nil }
        saveAISettings(updated)
    }

    public func setProperNounDetectionMode(_ mode: ProperNounDetectionMode) {
        var updated = aiSettings
        updated.properNounDetectionMode = mode
        saveAISettings(updated)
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
